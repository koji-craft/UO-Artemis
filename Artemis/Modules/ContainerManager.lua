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
ContainerWindow.IgnoreItems     = ContainerWindow.IgnoreItems     or {} -- BUG-401: Prevent nil crash in Actions.IgnoreItemRequestTargetInfoReceived (5747)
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
ContainerWindow.NormalGridState  = ContainerWindow.NormalGridState  or {} -- [id] = { startRow, lastOff }
ContainerWindow.ListScrollState  = ContainerWindow.ListScrollState  or {} -- [id] = { startRow, lastOff }
ContainerWindow.VendorContainers    = ContainerWindow.VendorContainers    or {} -- [id] = true (BUG-322: player vendor / mobile container cache)
ContainerWindow.PendingProtOplWatch = ContainerWindow.PendingProtOplWatch or {} -- [id] = { attempts, nextCheckAt } (BUG-324: async world chest OPL confirmation)

function ContainerWindow.WatchContainerProtOpl(id)
    local numId = tonumber(id) or 0
    if numId <= 0 then return end
    if ContainerWindow.PendingProtOplWatch[numId] then return end
    local nowClk = (Interface and Interface.TimeSinceLogin) or 0
    ContainerWindow.PendingProtOplWatch[numId] = {
        attempts    = 0,
        nextCheckAt = nowClk + 0.18,
    }
end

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
ContainerWindow.BankOpenedWindowUntil = ContainerWindow.BankOpenedWindowUntil or 0

-- [BUG-612] Always query live EQPOS_BANK dynamically so first-time bank open never stays stuck at 0
function ContainerWindow.ResolvePlayerBankId()
    local bankId = 0
    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BANK then
        local slot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BANK]
        if slot and tonumber(slot.objectId) and tonumber(slot.objectId) > 0 then
            bankId = tonumber(slot.objectId)
            ContainerWindow.PlayerBank = bankId
            return bankId
        end
    end
    return tonumber(ContainerWindow.PlayerBank) or 0
end

-- [BUG-612] Auxiliary bank-open signal (OpenBankbox 120 or "Bank container has"/"銀行の貸金庫には" chat line)
function ContainerWindow.NotifyBankOpenedSignal(durationSec)
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    local dur = tonumber(durationSec) or 2.5
    local untilT = now + dur
    if untilT > (ContainerWindow.BankOpenedWindowUntil or 0) then
        ContainerWindow.BankOpenedWindowUntil = untilT
    end
end

-- [BUG-612] Unified dynamic player Bank Box detector (EQPOS_BANK + player-owned layer-29 container + bank-open signal)
function ContainerWindow.IsPlayerBankContainer(id)
    local numId = tonumber(id) or 0
    if numId <= 0 then return false end

    local bankId = ContainerWindow.ResolvePlayerBankId()
    if bankId > 0 and numId == bankId then
        return true
    end

    if ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(numId) then
        return false
    end
    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId]
    local cData    = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[numId]
    local isCorpse = (openInfo and openInfo.isCorpse == true) or (cData and cData.isCorpse == true)
    if isCorpse then
        return false
    end

    local gumpId   = (openInfo and tonumber(openInfo.gumpID)) or (cData and tonumber(cData.gumpNum)) or 0
    local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
    local objInfo  = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[numId]

    -- Fallback 1: Container directly attached to PlayerId (Layer 29 equipment-slot container such as Bank Box)
    if playerId > 0 and objInfo and tonumber(objInfo.containerId) == playerId then
        if bankId == 0 and gumpId == 74 then
            ContainerWindow.PlayerBank = numId
        end
        return true
    end

    -- Fallback 2: Root Metal Chest (gumpID==74) opened within 2.5s of OpenBankbox(120) or bank system message
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    if bankId == 0 and gumpId == 74 and now <= (ContainerWindow.BankOpenedWindowUntil or 0) then
        local parentId = 0
        if objInfo and tonumber(objInfo.containerId) and tonumber(objInfo.containerId) > 0 then
            parentId = tonumber(objInfo.containerId)
        elseif ContainerWindow.ParentContainerMap and tonumber(ContainerWindow.ParentContainerMap[numId]) then
            parentId = tonumber(ContainerWindow.ParentContainerMap[numId]) or 0
        end
        if parentId == 0 or parentId == playerId then
            ContainerWindow.PlayerBank = numId
            return true
        end
    end

    return false
end

-- [BUG-612] Returns true if id is the player's Bank Box OR any nested sub-container inside it (up to 6 levels)
function ContainerWindow.IsInPlayerBankHierarchy(id)
    local numId = tonumber(id) or 0
    if numId <= 0 then return false end
    if ContainerWindow.IsPlayerBankContainer(numId) then
        return true
    end
    local cur = numId
    for _ = 1, 6 do
        local pId = ContainerWindow.ResolveParentContainerId and ContainerWindow.ResolveParentContainerId(cur) or 0
        if not pId or pId == 0 or pId == cur then
            break
        end
        if ContainerWindow.IsPlayerBankContainer(pId) then
            return true
        end
        cur = pId
    end
    return false
end

-- [BUG-612] Live EQPOS_BANK equipment slot listener: syncs PlayerBank immediately & clears stale world-chest watch
function ContainerWindow.OnPlayerEquipmentSlotUpdate()
    if not (WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_BANK) then
        return
    end
    local updSlot = WindowData.UpdateInstanceId
    if updSlot ~= nil and updSlot ~= EquipmentData.EQPOS_BANK then
        return
    end
    local bankSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BANK]
    local bankId = (bankSlot and tonumber(bankSlot.objectId)) or 0
    if bankId <= 0 then return end

    local prevBank = tonumber(ContainerWindow.PlayerBank) or 0
    ContainerWindow.PlayerBank = bankId

    if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[bankId] then
        if ContainerWindow.PendingProtOplWatch then
            ContainerWindow.PendingProtOplWatch[bankId] = nil
        end
        if ContainerWindow.ConfirmedWorldChests then
            ContainerWindow.ConfirmedWorldChests[bankId] = nil
        end
        if prevBank ~= bankId then
            if ContainerWindow.UpdateContainerTitle then
                pcall(ContainerWindow.UpdateContainerTitle, bankId)
            end
            if ContainerWindow.UpdateHeaderControls then
                pcall(ContainerWindow.UpdateHeaderControls, bankId)
            end
        end
        local rda = Artemis and Artemis.RareDropAlert
        if rda then
            local cData = WindowData.ContainerWindow and WindowData.ContainerWindow[bankId]
            if rda.MarkIgnoredContainerItems and cData and cData.ContainedItems then
                pcall(rda.MarkIgnoredContainerItems, bankId, cData.ContainedItems, cData.numItems)
            end
            if rda.ClearHighlightsForContainer then
                pcall(rda.ClearHighlightsForContainer, bankId)
            end
        end
    end
end
ContainerWindow.EnableWorldChestRightClickLoot = true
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

function ContainerWindow.SetBackpackOpenState(isOpen, scheduleFlush)
    local bVal = (isOpen == true)
    if Interface then
        Interface.BackpackOpen = bVal
    end
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
        Artemis.DataStore.SaveBoolean("Artemis_BackpackOpen", bVal)
        Artemis.DataStore.SaveBoolean("BackpackOpen", bVal)
    end
    if not bVal then
        ContainerWindow._BpClosedByUserThisSession = true
        -- BUG-471: Explicit user close immediately clears recent-visibility snapshot and pre-death reopen flag
        ContainerWindow._LastBpVisibleAt           = -999
        ContainerWindow._BpWasOpenBeforeDeath      = false
        local bpId = tonumber(ContainerWindow.PlayerBackpack) or 0
        if bpId > 0 and ContainerWindow.PendingReopen then
            ContainerWindow.PendingReopen[bpId] = nil
        end
    else
        ContainerWindow._BpClosedByUserThisSession = false
    end
    if scheduleFlush == true and not (Interface and Interface.IsShuttingDown) then
        local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
        ContainerWindow._FlushBpOpenStateAt = math.max(now + 1.0, 3.0)
    end
end

function ContainerWindow.GetBackpackOpenState(readOnly)
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
        local explicit = Artemis.DataStore.LoadBoolean("Artemis_BackpackOpen", nil)
        if explicit ~= nil then
            return (explicit == true)
        end
        if not readOnly then
            ContainerWindow.SetBackpackOpenState(true, false)
        end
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
                ContainerWindow.SetBackpackOpenState(false, true)
            elseif DoesWindowNameExist(windowName) then
                WindowSetShowing(windowName, true)
                ContainerWindow.SetBackpackOpenState(true, true)
            else
                ContainerWindow.SetBackpackOpenState(true, true)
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
ContainerWindow.PendingObjectInfo = ContainerWindow.PendingObjectInfo or {}

local function IsTrackedContainerObject(objectId)
    if ContainerWindow.SelfRegisteredObjInfo and ContainerWindow.SelfRegisteredObjInfo[objectId] then
        return true
    end
    if ContainerWindow.RegisteredItems then
        for _, items in pairs(ContainerWindow.RegisteredItems) do
            if items and items[objectId] then
                return true
            end
        end
    end
    return false
end

local function IsFreeformMode(id)
    if not id or id == 0 then return false end
    return (ContainerWindow.HybridModes and ContainerWindow.HybridModes[id] == "2D_Freeform")
        or (ContainerWindow.ViewModes and ContainerWindow.ViewModes[id] == "Freeform")
end

-- BUG-480: Keep RegisterWindowData subscription alive when ObjectInfo is still nil for tracked container items
-- so asynchronous server arrival triggers HandleUpdateObjectEvent instead of being silently dropped.
function ContainerWindow.EnsureObjectInfo(objectId, forceRefresh, keepPending)
    if not objectId or objectId == 0 or not WindowData or not WindowData.ObjectInfo then
        return nil
    end
    ContainerWindow.PendingObjectInfo = ContainerWindow.PendingObjectInfo or {}
    local shouldKeepPending = (keepPending == true) or (keepPending ~= false and IsTrackedContainerObject(objectId))

    if forceRefresh and WindowData.ObjectInfo[objectId] and UnregisterWindowData then
        local hadHotbarRef = (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[objectId] ~= nil)
        ContainerWindow.PendingObjectInfo[objectId] = nil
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
        if not WindowData.ObjectInfo[objectId] then
            if shouldKeepPending then
                ContainerWindow.PendingObjectInfo[objectId] = true
            elseif UnregisterWindowData then
                pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
            end
        end
        return WindowData.ObjectInfo[objectId]
    end

    if WindowData.ObjectInfo[objectId] then
        ContainerWindow.PendingObjectInfo[objectId] = nil
        return WindowData.ObjectInfo[objectId]
    end

    if ContainerWindow.PendingObjectInfo[objectId] then
        -- Already waiting on an active RegisterWindowData subscription; avoid double-registering or unregistering it
        return nil
    end

    if RegisterWindowData then
        pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
    end
    if not WindowData.ObjectInfo[objectId] then
        if shouldKeepPending then
            ContainerWindow.PendingObjectInfo[objectId] = true
        elseif UnregisterWindowData then
            pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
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
                if ContainerWindow.PendingObjectInfo then
                    ContainerWindow.PendingObjectInfo[itemId] = nil
                end
                pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
            end
        end
    end
    ContainerWindow.RegisteredItems[id] = {}
    if releaseSelf ~= false and ContainerWindow.SelfRegisteredObjInfo and ContainerWindow.SelfRegisteredObjInfo[id] then
        ContainerWindow.SelfRegisteredObjInfo[id] = nil
        if ContainerWindow.CanUnregisterObjectInfo(id, id) and WindowData and WindowData.ObjectInfo then
            if ContainerWindow.PendingObjectInfo then
                ContainerWindow.PendingObjectInfo[id] = nil
            end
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

    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    local cData    = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local isCorpse = (openInfo and openInfo.isCorpse == true)
        or (cData and cData.isCorpse == true)
        or (openInfo and openInfo.gumpID == 9)

    ContainerWindow.SelfRegisteredObjInfo = ContainerWindow.SelfRegisteredObjInfo or {}
    if not isCorpse and WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[id] then
        ContainerWindow.SelfRegisteredObjInfo[id] = true
        ContainerWindow.EnsureObjectInfo(id, false, true)
    end

    local itemData = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
    local objType  = itemData and tonumber(itemData.objectType) or 0
    local hueId    = itemData and tonumber(itemData.hueId) or 0
    if objType == 8198 then
        isCorpse = true
    end

    -- R-01-1: Replace UOSA's debug green "Corpse" tileart (0x2006 / 8198) with our custom 3D Corpse icon
    if isCorpse then
        WindowSetDimensions(iconWin, 32, 32)
        DynamicImageSetTextureDimensions(iconWin, 64, 64)
        DynamicImageSetTextureScale(iconWin, 1.0)
        DynamicImageSetTexture(iconWin, "ui_icon_corpse", 0, 0)
        WindowSetTintColor(iconWin, 255, 255, 255)
        WindowSetAlpha(iconWin, 1.0)
        WindowClearAnchors(iconWin)
        WindowAddAnchor(iconWin, "center", slotWin, "center", 0, 0)
        WindowSetShowing(slotWin, true)
        WindowSetShowing(iconWin, true)
        return
    end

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

function ContainerWindow.UpdateBackpackWeightDisplay(id, winW, leftEndX, rightStartX)
    id = tonumber(id) or ContainerWindow.PlayerBackpack
    if not id or id == 0 then return end
    local this = "ContainerWindow_" .. tostring(id)
    if not DoesWindowNameExist(this) then return end

    local iconWin = this .. "WeightIcon"
    local lblWin  = this .. "WeightLabel"
    local isRootBp = (ContainerWindow.IsPlayerPrimaryBackpack(id) == true)

    if not isRootBp then
        if DoesWindowNameExist(iconWin) then
            WindowSetShowing(iconWin, false)
        end
        if DoesWindowNameExist(lblWin) then
            WindowSetShowing(lblWin, false)
        end
        return
    end

    local hdrParent = DoesWindowNameExist(this .. "HeaderBar") and (this .. "HeaderBar") or this
    if not DoesWindowNameExist(iconWin) then
        CreateWindowFromTemplate(iconWin, "ArtemisFieldSpriteTemplate", hdrParent)
        DynamicImageSetTextureDimensions(iconWin, 64, 64)
        DynamicImageSetTexture(iconWin, "ui_stat_weight", 0, 0)
        DynamicImageSetTextureScale(iconWin, 1.0)
        WindowSetDimensions(iconWin, 14, 14)
        if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
            WindowSetLayer(iconWin, Window.Layers.OVERLAY)
        end
    end
    if not DoesWindowNameExist(lblWin) then
        CreateWindowFromTemplate(lblWin, "ArtemisLabelLeftTemplate", hdrParent)
        if LabelSetWordWrap then
            LabelSetWordWrap(lblWin, false)
        end
        WindowSetDimensions(lblWin, 88, 20)
        if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
            WindowSetLayer(lblWin, Window.Layers.OVERLAY)
        end
    end

    if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Type and not ContainerWindow._PlayerStatusSubscribed then
        ContainerWindow._PlayerStatusSubscribed = true
        if not WindowData.PlayerStatus.MaxWeight or tonumber(WindowData.PlayerStatus.MaxWeight) == 0 then
            pcall(RegisterWindowData, WindowData.PlayerStatus.Type, 0)
        end
    end

    local ps   = WindowData and WindowData.PlayerStatus
    local curW = tonumber(ps and ps.Weight) or 0
    local maxW = tonumber(ps and ps.MaxWeight) or 0

    local col
    if maxW > 0 and curW >= maxW then
        col = { r = 255, g = 85, b = 85 }
    elseif maxW > 0 and curW >= math.floor(maxW * 0.9) then
        col = { r = 255, g = 175, b = 60 }
    else
        col = { r = 215, g = 232, b = 250 }
    end

    local winScale = (ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(id)) or 1.0
    if not winW then
        winW = WindowGetDimensions(this)
    end
    winW = math.max(196, tonumber(winW) or 248)

    local info = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    if leftEndX ~= nil then
        if info then info.row2LeftEndX = leftEndX end
    else
        leftEndX = (info and tonumber(info.row2LeftEndX)) or 127
    end
    if rightStartX ~= nil then
        if info then info.row2RightStartX = rightStartX end
    else
        rightStartX = (info and tonumber(info.row2RightStartX)) or (winW - 32)
    end

    -- BUG-382: Center weight readout inside Row 2 toolbar gap between left action icons & right ViewButton
    local gapLeft  = leftEndX + 3
    local gapRight = rightStartX - 3
    local availW   = gapRight - gapLeft

    if availW < 24 then
        -- Tier 3: Extremely narrow -> hide both to prevent any icon overlap
        WindowSetShowing(iconWin, false)
        WindowSetShowing(lblWin, false)
        return
    end

    local fullStr   = string.format("%d/%d", curW, maxW)
    local baseScale = 0.68
    local iconSz    = 14
    local iconGap   = 1
    local estFullW  = math.ceil(#fullStr * 6.85)
    local tier1Need = iconSz + iconGap + estFullW

    local showIcon = false
    local dispStr  = fullStr
    local effScale = baseScale
    local estTextW = estFullW

    if availW >= tier1Need then
        -- Tier 1: Standard 5+ cols / List / Freeform -> 14x14 icon + 0.68x "cur/max"
        showIcon = true
    else
        -- Tier 2: Narrow 4-col -> drop icon first, shrink down to 0.56x, fallback to "curW"
        showIcon = false
        if estFullW <= availW then
            effScale = baseScale
            estTextW = estFullW
        else
            local rawEst = math.max(1, #fullStr * 10.1)
            local fitSc = math.floor((availW / rawEst) * 100) / 100
            if fitSc >= 0.56 then
                effScale = math.min(baseScale, fitSc)
                estTextW = math.ceil(rawEst * effScale)
            else
                dispStr  = tostring(curW)
                local rawCur = math.max(1, #dispStr * 10.1)
                effScale = math.min(0.62, math.max(0.54, math.floor((availW / rawCur) * 100) / 100))
                estTextW = math.ceil(rawCur * effScale)
            end
        end
    end

    -- Set text first to measure actual pixel width when available (clamped cleanly inside availW)
    WindowSetScale(lblWin, effScale * winScale)
    WindowSetDimensions(lblWin, 160, 20)
    LabelSetTextColor(lblWin, (col.r == 255) and 254 or 255, col.g, col.b)
    LabelSetTextColor(lblWin, col.r, col.g, col.b)
    LabelSetText(lblWin, W(dispStr))

    local measuredW = estTextW
    if LabelGetTextDimensions then
        local rawDim = tonumber((LabelGetTextDimensions(lblWin))) or 0
        if rawDim > 1 then
            local pxDim = math.ceil(rawDim * effScale)
            if pxDim > 4 and pxDim < 220 then
                measuredW = pxDim
            end
        end
    end

    if showIcon and (iconSz + iconGap + measuredW) > availW then
        -- Re-verify against real C++ glyph width; gracefully step down to Tier 2 if tight
        showIcon = false
        if measuredW > availW then
            local ratio = availW / math.max(1, measuredW)
            local nextSc = math.floor(effScale * ratio * 100) / 100
            if nextSc >= 0.56 then
                effScale = nextSc
                WindowSetScale(lblWin, effScale * winScale)
                measuredW = math.min(availW, math.ceil(measuredW * (effScale / baseScale)))
            end
        end
    end

    local totalW = (showIcon and (iconSz + iconGap) or 0) + math.min(measuredW, showIcon and (availW - iconSz - iconGap) or availW)
    local startX = gapLeft + math.max(0, math.floor((availW - totalW) * 0.5 + 0.5))
    local lblX   = showIcon and (startX + iconSz + iconGap) or startX
    local maxLblW = math.max(12, gapRight - lblX)

    if showIcon then
        WindowSetDimensions(iconWin, iconSz, iconSz)
        DynamicImageSetTextureDimensions(iconWin, 64, 64)
        DynamicImageSetTextureScale(iconWin, 1.0)
        DynamicImageSetTexture(iconWin, "ui_stat_weight", 0, 0)
        WindowSetTintColor(iconWin, 255, 255, 255)
        WindowSetAlpha(iconWin, 1.0)
        WindowSetScale(iconWin, winScale)
        WindowClearAnchors(iconWin)
        WindowAddAnchor(iconWin, "topleft", this, "topleft", startX, 44)
        WindowSetShowing(iconWin, true)
    else
        WindowSetShowing(iconWin, false)
    end

    WindowSetDimensions(lblWin, math.max(16, math.floor(maxLblW / effScale)), 20)
    LabelSetTextColor(lblWin, (col.r == 255) and 254 or 255, col.g, col.b)
    LabelSetTextColor(lblWin, col.r, col.g, col.b)
    LabelSetText(lblWin, W(dispStr))
    WindowClearAnchors(lblWin)
    WindowAddAnchor(lblWin, "topleft", this, "topleft", lblX, 44)
    WindowSetShowing(lblWin, true)
end

function ContainerWindow.OnPlayerStatusUpdate()
    local activeWin = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
    local id = (activeWin and DoesWindowNameExist(activeWin) and tonumber(WindowGetId(activeWin))) or ContainerWindow.PlayerBackpack
    if id and id ~= 0 then
        ContainerWindow.UpdateBackpackWeightDisplay(id)
    end
    if ContainerWindow.PlayerBackpack and ContainerWindow.PlayerBackpack ~= 0 and ContainerWindow.PlayerBackpack ~= id then
        ContainerWindow.UpdateBackpackWeightDisplay(ContainerWindow.PlayerBackpack)
    end
end

function ContainerWindow.CheckPlayerCorpseRecovered(id, isClosing)
    if not (MapWindow and MapWindow.DeathLocation and MapWindow.ClearDeathLocation) then
        return
    end
    id = tonumber(id) or 0
    if id <= 0 then return end

    local info  = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local isCorpse = (cData and cData.isCorpse == true)
        or (info and info.isCorpse == true)
        or (info and info.gumpID == 9)
    if not isCorpse then return end

    local ps    = WindowData and WindowData.PlayerStatus
    local pid   = tonumber(ps and ps.PlayerId) or 0
    local curHp = tonumber(ps and ps.CurrentHealth) or 0
    local maxHp = tonumber(ps and ps.MaxHealth) or 0
    if pid <= 0 or maxHp <= 0 or curHp <= 0 then
        return
    end
    if IsPlayerDead then
        local okD, deadRes = pcall(IsPlayerDead)
        if okD and deadRes == true then
            return
        end
    end

    local dl = MapWindow.DeathLocation
    if not dl then return end

    local isNearDeath = false
    local pl = WindowData and WindowData.PlayerLocation
    if pl and pl.x and pl.y and dl.x and dl.y and (pl.facet or 0) == (dl.facet or 0) then
        local dist = math.max(math.abs((tonumber(pl.x) or 0) - (tonumber(dl.x) or 0)), math.abs((tonumber(pl.y) or 0) - (tonumber(dl.y) or 0)))
        if dist <= 18 then
            isNearDeath = true
        end
    end

    local isOwnCorpse = false
    local rawCName = (cData and cData.containerName and cData.containerName ~= L"" and cData.containerName ~= "")
        and string.lower(tostring(Artemis.S(cData.containerName) or "")) or ""
    local pNameW = (ps and ps.MobName) or (pid > 0 and WindowData and WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].MobName)
    local pName  = (pNameW and pNameW ~= L"" and pNameW ~= "") and string.lower(tostring(Artemis.S(pNameW) or "")) or ""
    if rawCName ~= "" and pName ~= "" and string.len(pName) >= 2 and string.find(rawCName, pName, 1, true) then
        isOwnCorpse = true
    end

    if not isOwnCorpse and not isNearDeath then
        return
    end

    local numItems = (cData and tonumber(cData.numItems)) or 0
    if info then
        if info.initialCorpseItems == nil then
            info.initialCorpseItems = numItems
        elseif numItems > info.initialCorpseItems then
            info.initialCorpseItems = numItems
        end
    end
    dl.corpseInteracted = true

    if numItems == 0 then
        pcall(MapWindow.ClearDeathLocation)
    elseif isClosing and (isOwnCorpse or (info and info.initialCorpseItems and numItems < info.initialCorpseItems)) then
        pcall(MapWindow.ClearDeathLocation)
    end
end

function ContainerWindow.Initialize()
    ContainerWindow.IgnoreItems = ContainerWindow.IgnoreItems or {}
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
        local nowOpen = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
        local wasPending = (ContainerWindow.PendingReopen and ContainerWindow.PendingReopen[id] ~= nil)
        ContainerWindow.PlayerBackpack = id
        if ContainerWindow.PendingReopen then
            ContainerWindow.PendingReopen[id] = nil
        end
        ContainerWindow.SetBackpackOpenState(true, (not wasPending) and (nowOpen >= 3.0))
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
    if ContainerWindow.IsPlayerPrimaryBackpack(id) and WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
        WindowRegisterEventHandler(this, WindowData.PlayerStatus.Event, "ContainerWindow.OnPlayerStatusUpdate")
        ContainerWindow.OpenContainers[id].hasPlayerStatusEvent = true
    end

    if WindowData.ContainerWindow[id] then
        pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, id)
    end
    RegisterWindowData(WindowData.ContainerWindow.Type, id)

    -- BUG-235: Silent login sub-container scan intercept -> hide immediately with zero flicker, skip heavy layout/pos save!
    local nowInit = (Interface and Interface.TimeSinceLogin) or 0
    local silentRec = ContainerWindow.SilentScanIds and ContainerWindow.SilentScanIds[id]
    if silentRec and nowInit <= (silentRec.expireAt or 0) then
        ContainerWindow.OpenContainers[id].isSilentScan = true
        WindowSetShowing(this, false)
        silentRec.windowOpenedAt = nowInit
        return
    end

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

    -- BUG-029 / BUG-345 / BUG-465 / BUG-612: Pre-register live OPL for non-corpse, non-bank containers (including backpack &
    -- sub-bags so recursive total item counts stay synced via ItemProperties.Event) and release on close.
    if not isCorpse and not ContainerWindow.IsInPlayerBankHierarchy(id) then
        local inBpHierarchy = ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(id) == true
        if WindowData and WindowData.ItemProperties and RegisterWindowData then
            if not WindowData.ItemProperties[id] then
                pcall(RegisterWindowData, WindowData.ItemProperties.Type, id)
                ContainerWindow.LiveContainerOplRegs = ContainerWindow.LiveContainerOplRegs or {}
                ContainerWindow.LiveContainerOplRegs[id] = true
            end
            if not inBpHierarchy then
                local pId = ContainerWindow.ResolveParentContainerId and ContainerWindow.ResolveParentContainerId(id) or 0
                if pId > 0 and pId ~= id and not ContainerWindow.IsInPlayerBankHierarchy(pId) and not ContainerWindow.IsInPlayerBackpackHierarchy(pId) then
                    if not WindowData.ItemProperties[pId] then
                        pcall(RegisterWindowData, WindowData.ItemProperties.Type, pId)
                    end
                end
            end
        end
        if WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Event then
            WindowRegisterEventHandler(this, WindowData.ItemProperties.Event, "ContainerWindow.OnContainerItemPropertiesUpdate")
            ContainerWindow.OpenContainers[id].hasItemPropsEvent = true
        end
        if not inBpHierarchy then
            if ContainerWindow.WatchContainerProtOpl then
                ContainerWindow.WatchContainerProtOpl(id)
            end
            -- [BUG-050] Notify TreasureHuntNavi when a ground treasure chest container is opened
            if (gumpID == 66 or gumpID == 73 or gumpID == 74 or gumpID == 62 or gumpID == 71 or gumpID == 78)
                and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnNearbyTreasureObjectObserved
            then
                local liveProps = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[id]
                pcall(Artemis.TreasureHuntNavi.OnNearbyTreasureObjectObserved, id, "container_opened", nil, liveProps)
            end
        end
    end

    -- Load per-container mode & Art Lock
    local loadedMode = ContainerWindow.LoadContainerMode(id, gumpID, isCorpse)

    -- Track whether C++ created this container while LegacyContainers was true (or after a Freeform reopen)
    -- BUG-552: Keep LegacyContainers=true in memory only (do NOT flush UserSettingsChanged to disk)
    local legOn = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.LegacyContainers == true)
    if not legOn and SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.LegacyContainers = true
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
ContainerWindow.CORPSE_DEFAULT_POS = { x = 360, y = 160 }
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
    if numId == ContainerWindow.PlayerBackpack or ContainerWindow.IsPlayerBankContainer(numId) then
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
    if not objInfo and ContainerWindow.EnsureObjectInfo then
        objInfo = ContainerWindow.EnsureObjectInfo(numId, false, false)
    end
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
            local defX = math.max(20, math.floor(screenW - winW - 8))
            local defY = math.max(20, math.floor(screenH - winH - 25))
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

function ContainerWindow.IsTransientWorldContainer(id, openInfo)
    local numId = tonumber(id)
    if not numId or numId == 0 then return false end
    local info = openInfo or (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId])
    if info and info.isCorpse == true then return false end
    if ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(numId) then
        return false
    end
    if ContainerWindow.IsInPlayerBankHierarchy and ContainerWindow.IsInPlayerBankHierarchy(numId) then
        return false
    end
    if ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(numId) then
        return false
    end
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[numId]
    if ContainerWindow.IsVendorOrMobileContainer and ContainerWindow.IsVendorOrMobileContainer(numId, cData) == true then
        return false
    end
    if ContainerWindow.IsContainerSecuredOrProtected then
        local isProtected = ContainerWindow.IsContainerSecuredOrProtected(numId)
        if isProtected == true then
            return false
        end
    end
    local parentId = ContainerWindow.ResolveParentContainerId and ContainerWindow.ResolveParentContainerId(numId) or 0
    if parentId and parentId > 0 and parentId ~= numId then
        return false
    end
    return true
end

local function HasOtherOpenInPosCategory(excludeId, category)
    if not category or not ContainerWindow.OpenContainers then return false end
    local numExclude = tonumber(excludeId) or 0
    for otherId, otherInfo in pairs(ContainerWindow.OpenContainers) do
        local numOther = tonumber(otherId) or 0
        if numOther ~= numExclude and otherInfo and otherInfo.open and DoesWindowNameExist("ContainerWindow_" .. tostring(numOther)) then
            if category == "corpse" then
                if otherInfo.isCorpse == true or otherInfo.posCategory == "corpse" then
                    return true
                end
            elseif category == "world" then
                if otherInfo.posCategory == "world"
                    or (otherInfo.posCategory == "saved" and ContainerWindow.IsTransientWorldContainer(numOther, otherInfo)) then
                    return true
                end
            elseif otherInfo.posCategory == category then
                return true
            end
        end
    end
    return false
end

local function NotifyBasePosSaved(isCorpse, ux, uy)
    local msg = isCorpse
        and string.format("[Artemis] 死体の基準位置を記憶しました (%d, %d)", ux, uy)
        or  string.format("[Artemis] 宝箱の基準位置を記憶しました (%d, %d)", ux, uy)
    if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
        pcall(WindowUtils.ChatPrint, W(msg), SystemData.ChatLogFilters.SYSTEM)
    elseif TextLogAddEntry and SystemData and SystemData.ChatLogFilters then
        pcall(TextLogAddEntry, "Chat", SystemData.ChatLogFilters.SYSTEM, W(msg))
    end
end

function ContainerWindow.ResetContainerPosition(id)
    local numId = tonumber(id)
    if not numId or numId == 0 then return end
    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId]
    local isCorpse = (openInfo and openInfo.isCorpse == true)
    local isTransient = (not isCorpse) and ContainerWindow.IsTransientWorldContainer(numId, openInfo)
    if isCorpse then
        Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosX", ContainerWindow.CORPSE_DEFAULT_POS.x)
        Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosY", ContainerWindow.CORPSE_DEFAULT_POS.y)
    else
        if isTransient then
            Artemis.DataStore.SaveNumber("Artemis_WorldBagBasePosX", ContainerWindow.WORLD_DEFAULT_POS.x)
            Artemis.DataStore.SaveNumber("Artemis_WorldBagBasePosY", ContainerWindow.WORLD_DEFAULT_POS.y)
        end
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

function ContainerWindow.SaveContainerPosition(id, isExplicit)
    if not id or id == 0 then return end
    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    if (not isExplicit) and Artemis and Artemis.UILock and not Artemis._AllowPositionSaveDuringLock then return end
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
            local isCorpse = (openInfo and openInfo.isCorpse == true)
            local isTransient = (not isCorpse) and ContainerWindow.IsTransientWorldContainer(id, openInfo)
            if isCorpse or isTransient then
                local category = isCorpse and "corpse" or "world"
                -- Prevent 2nd+ cascaded window nudges from drifting the shared anchor unless explicitly saved
                if (not isExplicit) and openInfo and (openInfo.cascadeSlot or 0) > 0 and HasOtherOpenInPosCategory(id, category) then
                    return
                end
                -- Save shared Base Position only (zero per-corpse / per-chest ID bloat in SavedBagPosLRU!)
                if isCorpse then
                    Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosX", ux)
                    Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosY", uy)
                else
                    Artemis.DataStore.SaveNumber("Artemis_WorldBagBasePosX", ux)
                    Artemis.DataStore.SaveNumber("Artemis_WorldBagBasePosY", uy)
                end
                if isExplicit then
                    if openInfo then
                        openInfo.cascadeSlot = 0
                        openInfo.posCategory = category
                    end
                    NotifyBasePosSaved(isCorpse, ux, uy)
                end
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
    if Interface and Interface.IsShuttingDown then return end
    local this = SystemData.ActiveWindow.name
    local id = WindowGetId(this)
    if not id or id == 0 then return end

    local openInfo = ContainerWindow.OpenContainers[id]
    ContainerWindow.CheckPlayerCorpseRecovered(id, true)
    if openInfo and openInfo.hasPlayerStatusEvent and WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event and DoesWindowNameExist(this) then
        pcall(WindowUnregisterEventHandler, this, WindowData.PlayerStatus.Event)
    end
    -- Only save position on close if moved (corpse/transient world chest) or NOT an untouched cascading container / silent login scan
    -- (prevents opening 50 house chests or silent login scan from evicting/polluting user's SavedBagPosLRU!)
    if openInfo and not openInfo.isSilentScan and not (Artemis and Artemis._SuppressTemplateCloseSave) and DoesWindowNameExist("ContainerWindow_" .. id) then
        local isSharedBase = (openInfo.isCorpse == true)
            or (ContainerWindow.IsTransientWorldContainer and ContainerWindow.IsTransientWorldContainer(id, openInfo) == true)
        if isSharedBase then
            local ux, uy = ContainerWindow.GetWindowUIPosition(id)
            if ux and uy and openInfo.appliedX and openInfo.appliedY
                and (math.abs(ux - openInfo.appliedX) > 4 or math.abs(uy - openInfo.appliedY) > 4) then
                ContainerWindow.SaveContainerPosition(id, false)
            end
        elseif not openInfo.cascading then
            ContainerWindow.SaveContainerPosition(id, false)
        end
    end

    if GumpManagerOnCloseContainer then
        pcall(GumpManagerOnCloseContainer, id)
    end

    local isSilentClose = (openInfo and openInfo.isSilentScan == true)
    local cDataClose = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local isCorpseClose = ((openInfo and openInfo.isCorpse == true) or (cDataClose and cDataClose.isCorpse == true))
    local isTransientClose = isCorpseClose
        or (ContainerWindow.IsTransientWorldContainer and ContainerWindow.IsTransientWorldContainer(id, openInfo) == true)

    ContainerWindow.SnapshotPlayerSubBagItems(id, isSilentClose)
    ContainerWindow.ReleaseChargeQueueForContainer(id, isSilentClose)

    -- BUG-575 (ML-06): Purge ItemLocationMap / NewItems entries belonging to this closed container
    local regMap = ContainerWindow.RegisteredItems and ContainerWindow.RegisteredItems[id]
    if regMap then
        for oid, _ in pairs(regMap) do
            if ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[oid]
                and ContainerWindow.ItemLocationMap[oid].containerId == id then
                ContainerWindow.ItemLocationMap[oid] = nil
            end
            if ContainerWindow.NewItems then
                ContainerWindow.NewItems[oid] = nil
            end
        end
    end
    if cDataClose and cDataClose.ContainedItems then
        for i = 1, (cDataClose.numItems or #cDataClose.ContainedItems) do
            local ent = cDataClose.ContainedItems[i]
            local oid = ent and ent.objectId
            if oid and oid ~= 0 then
                if ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[oid]
                    and ContainerWindow.ItemLocationMap[oid].containerId == id then
                    ContainerWindow.ItemLocationMap[oid] = nil
                end
                if ContainerWindow.NewItems then
                    ContainerWindow.NewItems[oid] = nil
                end
            end
        end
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

    -- BUG-575 (ML-04): Unregister ContainerWindow unconditionally even if Lua table has not populated yet
    if WindowData and WindowData.ContainerWindow and UnregisterWindowData then
        pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, id)
    end

    if openInfo and openInfo.hasItemPropsEvent and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Event and DoesWindowNameExist(this) then
        pcall(WindowUnregisterEventHandler, this, WindowData.ItemProperties.Event)
    end
    ContainerWindow.OpenContainers[id] = nil
    if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OnContainerClosed then
        pcall(Artemis.ContainerSearch.OnContainerClosed, id)
    end
    if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.ClearHighlightsForContainer then
        pcall(Artemis.RareDropAlert.ClearHighlightsForContainer, id)
    end
    if ContainerWindow.DetectedMaxItems then
        ContainerWindow.DetectedMaxItems[id] = nil
    end
    if ContainerWindow.PendingMaxItemsProps then
        local pmReq = ContainerWindow.PendingMaxItemsProps[id]
        ContainerWindow.PendingMaxItemsProps[id] = nil
        if pmReq and pmReq.registeredByUs and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover ~= id then
            local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(id))
                or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[id] ~= nil)
            if not isPinned and UnregisterWindowData then
                pcall(UnregisterWindowData, WindowData.ItemProperties.Type, id)
            end
        end
    end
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
    if ContainerWindow.RecentNewBurst then
        ContainerWindow.RecentNewBurst[id] = nil
    end
    if ContainerWindow.VendorContainers then
        ContainerWindow.VendorContainers[id] = nil
    end
    if ContainerWindow.ConfirmedWorldChests then
        ContainerWindow.ConfirmedWorldChests[id] = nil
    end
    if ContainerWindow._LastLootBlockReason then
        ContainerWindow._LastLootBlockReason[id] = nil
    end
    if ContainerWindow._ProtectMarkTopRight then
        ContainerWindow._ProtectMarkTopRight[id] = nil
    end
    if ContainerWindow._QuantityTopLeft then
        ContainerWindow._QuantityTopLeft[id] = nil
    end
    if ContainerWindow.SavedGridIndices then
        ContainerWindow.SavedGridIndices[id] = nil
    end
    if ContainerWindow.PendingDropGridIndex then
        ContainerWindow.PendingDropGridIndex[id] = nil
    end
    if ContainerWindow._RBtnSuppressClose then
        ContainerWindow._RBtnSuppressClose[id] = nil
    end
    if ContainerWindow.GridToSlotMap then
        ContainerWindow.GridToSlotMap[id] = nil
    end
    -- Purge per-container mode/lock metadata for corpses and transient non-player containers
    if isTransientClose and not ContainerWindow.IsPlayerPrimaryBackpack(id) then
        if ContainerWindow.PosLocks then ContainerWindow.PosLocks[id] = nil end
        if ContainerWindow.SizeLocks then ContainerWindow.SizeLocks[id] = nil end
        if ContainerWindow.ArtLocks then ContainerWindow.ArtLocks[id] = nil end
        if ContainerWindow.HybridModes then ContainerWindow.HybridModes[id] = nil end
        if ContainerWindow.ViewModes then ContainerWindow.ViewModes[id] = nil end
        if ContainerWindow.ParentContainerMap then ContainerWindow.ParentContainerMap[id] = nil end
        if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ClearContainerOverride then
            Artemis.ContainerFilter.ClearContainerOverride(id)
        elseif Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ContainerOverrides then
            Artemis.ContainerFilter.ContainerOverrides[id] = nil
        end
    end
    if ContainerWindow.LiveContainerOplRegs and ContainerWindow.LiveContainerOplRegs[id] then
        ContainerWindow.LiveContainerOplRegs[id] = nil
        if WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover ~= id then
            local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(id))
            if not isPinned and UnregisterWindowData then
                pcall(UnregisterWindowData, WindowData.ItemProperties.Type, id)
            end
        end
    end
    if ContainerWindow.PendingProtOplWatch then
        ContainerWindow.PendingProtOplWatch[id] = nil
    end
    if ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.containerId == id then
        ContainerWindow.HoveredSlot = nil
    end

    if ItemProperties and ItemProperties.GetCurrentWindow and ItemProperties.GetCurrentWindow() == this then
        ItemProperties.ClearMouseOverItem()
    end
    -- BUG-575 (ML-05): Purge UIBuilder / label color cache records belonging to this container window
    if Artemis and Artemis.UI and Artemis.UI.CleanupWindowRecords then
        pcall(Artemis.UI.CleanupWindowRecords, this)
    end
end

----------------------------------------------------------------
-- 4. Applying the 4 Hybrid Layouts (SA_Grid / 2D_Grid / 2D_Freeform / List)
----------------------------------------------------------------
function ContainerWindow.SetupLegacyGumpArt(id, gumpID, customScale)
    local this = "ContainerWindow_" .. id
    local scale = customScale or (SystemData and SystemData.FreeformInventory and SystemData.FreeformInventory.Scale) or 1.33
    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    WindowSetScale(this, uiScale)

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

function ContainerWindow.StyleHeaderButton(btnName, bgCol, borderCol, labelCol, labelStr, iconTex, iconTint, showOverlayLabel)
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
        local iconSz = string.find(btnName, "CloseButton", 1, true) and 16 or 20
        WindowSetDimensions(iconElem, iconSz, iconSz)
        DynamicImageSetTextureDimensions(iconElem, 64, 64)
        DynamicImageSetTextureScale(iconElem, 1.0)
        DynamicImageSetTexture(iconElem, iconTex, 0, 0)
        if iconTint then
            WindowSetTintColor(iconElem, iconTint.r or 255, iconTint.g or 255, iconTint.b or 255)
            WindowSetAlpha(iconElem, iconTint.a or 1.0)
        else
            WindowSetTintColor(iconElem, 255, 255, 255)
            WindowSetAlpha(iconElem, 1.0)
        end
        WindowSetShowing(iconElem, true)
        if DoesWindowNameExist(btnName .. "Label") then
            if showOverlayLabel and labelStr and labelStr ~= "" then
                WindowSetShowing(btnName .. "Label", true)
                LabelSetText(btnName .. "Label", W(labelStr))
                if labelCol then
                    LabelSetTextColor(btnName .. "Label", labelCol.r, labelCol.g, labelCol.b)
                end
            else
                LabelSetText(btnName .. "Label", L"")
                WindowSetShowing(btnName .. "Label", false)
            end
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

-- [BUG-465] Extract recursive container (curCount, maxCount) from OPL Contents TIDs (1072241/1073839/1073840/1073841)
local function ExtractContainerCountsFromOPL(pData)
    if not pData or not pData.PropertiesTids or #pData.PropertiesTids == 0 then
        return nil, nil
    end
    local curCount, maxCount = nil, nil
    -- Pass 1: Direct PropertiesTidsParams array ("@1072241", curCount, maxCount, ...)
    local params = pData.PropertiesTidsParams
    if params then
        for i = 1, #params do
            local p = params[i]
            local pStr = (p ~= nil) and tostring(p) or ""
            if string.sub(pStr, 1, 1) == "@" then
                local tidNum = tonumber(string.sub(pStr, 2))
                if tidNum == 1072241 or tidNum == 1073839 or tidNum == 1073840 or tidNum == 1073841 then
                    local rawCur = string.gsub(tostring(params[i + 1] or ""), ",", "")
                    local c = tonumber(rawCur)
                    if c and c >= 0 then
                        curCount = math.floor(c)
                    end
                    local rawMax = string.gsub(tostring(params[i + 2] or ""), ",", "")
                    local m = tonumber(rawMax)
                    if m and m >= 1 then
                        maxCount = math.floor(m)
                    end
                    if curCount ~= nil or maxCount ~= nil then
                        break
                    end
                end
            end
        end
    end
    -- Pass 2: ItemProperties.BuildParamsArray token map (QuantityTid / 1_COUNT / 2_MAXCOUNT)
    if (curCount == nil or maxCount == nil) and ItemProperties and ItemProperties.BuildParamsArray then
        local okMap, pMap = pcall(ItemProperties.BuildParamsArray, pData)
        if okMap and pMap then
            local contentTids = { 1072241, 1073839, 1073840, 1073841 }
            local qTidMap = ItemPropertiesInfo and ItemPropertiesInfo.QuantityTid
            for _, tid in ipairs(contentTids) do
                local tTbl = pMap[tid]
                if type(tTbl) == "table" then
                    if curCount == nil then
                        local qTok = qTidMap and qTidMap[tid]
                        local rawCurVal = (qTok and tTbl[qTok]) or tTbl["1_COUNT"] or tTbl["~1_COUNT~"] or tTbl[1]
                        if rawCurVal ~= nil then
                            local c = tonumber(string.gsub(tostring(rawCurVal), ",", ""))
                            if c and c >= 0 then
                                curCount = math.floor(c)
                            end
                        end
                    end
                    if maxCount == nil then
                        local rawMaxVal = tTbl["2_MAXCOUNT"] or tTbl["~2_MAXCOUNT~"] or tTbl[2]
                        if rawMaxVal ~= nil then
                            local m = tonumber(string.gsub(tostring(rawMaxVal), ",", ""))
                            if m and m >= 1 then
                                maxCount = math.floor(m)
                            end
                        end
                    end
                    if curCount ~= nil or maxCount ~= nil then
                        break
                    end
                end
            end
        end
    end
    return curCount, maxCount
end

-- [BUG-465] Unified container title + OPL total count/max renderer (used by UpdateHeaderControls, UpdateContents & OPL updates)
function ContainerWindow.UpdateContainerTitle(id, winW, winScale)
    id = tonumber(id) or 0
    if id <= 0 then return end
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this .. "Title") then return end

    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    local cData    = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local isRoot   = ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(id) == true
    local isCorpse = (openInfo and openInfo.isCorpse == true) or (cData and cData.isCorpse == true)
    local isBank   = ContainerWindow.IsPlayerBankContainer(id)

    local rawName = (cData and cData.containerName and cData.containerName ~= L"" and cData.containerName ~= "")
        and Artemis.S(cData.containerName) or (isRoot and "バックパック" or "Container")
    local numItems = (cData and tonumber(cData.numItems)) or 0
    local compactMaxHdr = (not isCorpse and not isBank) and ContainerWindow.GetCompactSmallLimit and ContainerWindow.GetCompactSmallLimit(id) or nil

    local dispCur, dispMax = numItems, nil
    if not isCorpse and not isBank then
        local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[id]
        local oplCur, oplMax = ExtractContainerCountsFromOPL(pData)
        if compactMaxHdr then
            dispCur = (oplCur ~= nil) and oplCur or numItems
            dispMax = compactMaxHdr
        elseif oplCur ~= nil then
            dispCur = oplCur
            dispMax = oplMax or (isRoot and 125 or nil)
        end
    end

    local titleStr = (dispMax and dispMax >= 1)
        and string.format("%s (%d/%d)", rawName, dispCur, dispMax)
        or  string.format("%s (%d)", rawName, dispCur)
    LabelSetText(this .. "Title", W(titleStr))

    if winW and winScale then
        local rightPad = 72
        local titlePixelW = math.max(72, winW - rightPad)
        WindowSetDimensions(this .. "Title", math.floor(titlePixelW / 0.78), 22)
        WindowSetScale(this .. "Title", 0.78 * winScale)
    end

    local titleR, titleG, titleB = 238, 244, 252
    if dispMax and dispMax >= 1 then
        if dispCur >= dispMax then
            titleR, titleG, titleB = 255, 110, 110
        elseif dispMax > 12 and dispCur >= (dispMax - 10) then
            titleR, titleG, titleB = 255, 210, 96
        end
    end
    LabelSetTextColor(this .. "Title", titleR, titleG, titleB)
end

function ContainerWindow.OnContainerItemPropertiesUpdate()
    local updId = SystemData and SystemData.UpdateData and tonumber(SystemData.UpdateData.id) or 0
    if updId <= 0 then return end
    local dialog = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog()
    local winId = (dialog and tonumber(WindowGetId(dialog))) or 0
    if winId ~= updId then return end
    ContainerWindow.UpdateContainerTitle(winId)

    -- [BUG-629] Keep SubContCountCache & parent slot synced when an open nested sub-container receives its own OPL
    local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[winId]
    if pData and ExtractContainerCountsFromOPL then
        local oplCur = ExtractContainerCountsFromOPL(pData)
        if oplCur ~= nil then
            if ContainerWindow.MarkConfirmedSubContainer then
                ContainerWindow.MarkConfirmedSubContainer(winId)
            end
            if ContainerWindow.SetSubContCountCacheEntry then
                ContainerWindow.SetSubContCountCacheEntry(winId, {
                    count = oplCur,
                    text  = nil,
                    kind  = "container",
                    at    = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
                })
            end
            if ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[winId] then
                local parentId = ContainerWindow.ItemLocationMap[winId].containerId
                if parentId and parentId ~= 0 and parentId ~= winId and DoesWindowNameExist("ContainerWindow_" .. parentId) then
                    ContainerWindow.UpdateObject("ContainerWindow_" .. parentId, winId)
                end
            end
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

    -- [BUG-060] 2-Row Header bar: fixed translucent smoke-black palette (decoupled from 7-theme switcher)
    local baseA    = ContainerWindow.GetBgOpacity and ContainerWindow.GetBgOpacity() or 0.72
    local wBorder  = { r = 78, g = 88, b = 104, a = 0.92 }
    local hBg      = { r = 12, g = 15, b = 22,  a = math.min(0.95, baseA + 0.14) }
    local hLine    = { r = 64, g = 74, b = 90,  a = 0.85 }
    local btnNBg   = { r = 24, g = 30, b = 42,  a = 0.92 }
    local btnNBdr  = { r = 82, g = 96, b = 118, a = 0.95 }
    if DoesWindowNameExist(this .. "HeaderBar") then
        WindowSetDimensions(this .. "HeaderBar", winW, 65)
        if DoesWindowNameExist(this .. "HeaderBarBorder") then
            WindowSetTintColor(this .. "HeaderBarBorder", wBorder.r, wBorder.g, wBorder.b)
            WindowSetAlpha(this .. "HeaderBarBorder", wBorder.a)
        end
        if DoesWindowNameExist(this .. "HeaderBarBg") then
            WindowSetTintColor(this .. "HeaderBarBg", hBg.r, hBg.g, hBg.b)
            WindowSetAlpha(this .. "HeaderBarBg", hBg.a)
            if DoesWindowNameExist(this .. "HeaderBarBgStripe") then
                WindowSetShowing(this .. "HeaderBarBgStripe", false)
            end
        end
        if DoesWindowNameExist(this .. "HeaderBarDivider") then
            WindowSetTintColor(this .. "HeaderBarDivider", hLine.r, hLine.g, hLine.b)
            WindowSetAlpha(this .. "HeaderBarDivider", hLine.a)
        end
    end

    -- Row 1 Left: Container Self-Icon (CC Beta style container sprite to the left of Title)
    ContainerWindow.UpdateContainerHeaderIcon(id)
    local winScale = ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(id) or 1.0

    -- Row 1 Right: Close button [X] (3D Red X Icon unified with MapWindow)
    ContainerWindow.StyleHeaderButton(
        this .. "CloseButton",
        { r = 115, g = 28, b = 36, a = 0.95 },
        { r = 235, g = 85, b = 85, a = 1.00 },
        { r = 255, g = 220, b = 220 },
        "",
        "ui_icon_sysmon_close"
    )

    -- [減光] (FilterDimBtn) is consolidated into the Right-Click Context Menu
    if DoesWindowNameExist(this .. "FilterDimBtn") then
        WindowSetShowing(this .. "FilterDimBtn", false)
    end

    -- Row 1 Center: Title + OPL recursive Item count/max (0.78x font scale matching CC Beta 11-12px glyph height; full width up to [X])
    local contCol = { r = 180, g = 194, b = 212 }
    ContainerWindow.UpdateContainerTitle(id, winW, winScale)
    if DoesWindowNameExist(this .. "Content") then
        LabelSetTextColor(this .. "Content", contCol.r, contCol.g, contCol.b)
    end
    if ContainerWindow.UpdateSlimCapacityHint then
        ContainerWindow.UpdateSlimCapacityHint(id, winW)
    end

    -- Row 2 Right: [ViewButton] (1-click View Mode cycle / Right-Click Container Settings Menu)
    if DoesWindowNameExist(this .. "ViewButton") then
        local viewIcon = "ui_icon_view_grid"
        if hybridMode == "2D_Freeform" then
            viewIcon = "ui_icon_view_free"
        elseif hybridMode == "List" then
            viewIcon = "ui_icon_view_list"
        end
        WindowClearAnchors(this .. "ViewButton")
        WindowAddAnchor(this .. "ViewButton", "topright", this .. "HeaderBar", "topright", -4, 40)
        WindowSetDimensions(this .. "ViewButton", 28, 22)
        ContainerWindow.StyleHeaderButton(
            this .. "ViewButton",
            btnNBg,
            btnNBdr,
            { r = 230, g = 238, b = 248 },
            "",
            viewIcon
        )
        WindowSetShowing(this .. "ViewButton", true)
    end
    if DoesWindowNameExist(this .. "ArtLockButton") then
        WindowSetShowing(this .. "ArtLockButton", false)
    end
    if DoesWindowNameExist(this .. "SizeLockButton") then
        WindowSetShowing(this .. "SizeLockButton", false)
    end
    if DoesWindowNameExist(this .. "PosLockButton") then
        WindowSetShowing(this .. "PosLockButton", false)
    end
    if DoesWindowNameExist(this .. "SplitButton") then
        WindowSetShowing(this .. "SplitButton", false)
    end

    -- Row 2 Left: 3D Icon Action Bar: [Loot (ルート)] -> [AgentOrg (整理)] -> [AgentRestock (補充)] -> [FilterCfgBtn (抽出)]
    local isRootBp  = ContainerWindow.IsPlayerPrimaryBackpack(id)
    local isBank    = ContainerWindow.IsPlayerBankContainer(id)
    local cDataHdr  = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local isCorpse  = ((cDataHdr and cDataHdr.isCorpse == true) or (ContainerWindow.OpenContainers[id] and ContainerWindow.OpenContainers[id].isCorpse == true))
    local gateBusy  = (Artemis and Artemis.ActionGate and Artemis.ActionGate.IsBusy and Artemis.ActionGate.IsBusy()) == true
    local cfMod     = Artemis and Artemis.ContainerFilter
    local csMod     = Artemis and Artemis.ContainerSearch
    local srchAct   = (csMod and csMod.IsActiveForContainer and csMod.IsActiveForContainer(id)) == true
    local srchCnt   = (srchAct and csMod and csMod.GetHitCountForContainer and csMod.GetHitCountForContainer(id)) or 0
    local fltActive = (cfMod and cfMod.ShouldFilterContainer and cfMod.ShouldFilterContainer(id)) == true
    local hitCnt    = 0
    if fltActive and cfMod and cfMod.EvalCache then
        local nItm = (cDataHdr and cDataHdr.numItems) or 0
        for k = 1, nItm do
            local ent = cDataHdr.ContainedItems and cDataHdr.ContainedItems[k]
            local ev  = ent and ent.objectId and cfMod.EvalCache[ent.objectId]
            if ev and ev.matched then
                hitCnt = hitCnt + 1
            end
        end
    end

    local nextRow2X = 6
    local function PlaceRow2ActionBtn(btnSuffix, show, btnW, bgCol, bdrCol, txtCol, txtStr, iconTex, iconTint, showOverlayLbl)
        local btn = this .. btnSuffix
        if not DoesWindowNameExist(btn) then return end
        WindowSetShowing(btn, show)
        if not show then return end
        local isIconBtn = (iconTex ~= nil and iconTex ~= "")
        local btnH = isIconBtn and 22 or 21
        local yPos = isIconBtn and 40 or 41
        WindowClearAnchors(btn)
        WindowAddAnchor(btn, "topleft", this .. "HeaderBar", "topleft", nextRow2X, yPos)
        WindowSetDimensions(btn, btnW, btnH)
        if DoesWindowNameExist(btn .. "Label") then
            local lblScale = 0.78 * winScale
            WindowSetDimensions(btn .. "Label", math.max(14, math.floor((btnW - 2) / 0.78 + 0.5)), 18)
            WindowSetScale(btn .. "Label", lblScale)
        end
        ContainerWindow.StyleHeaderButton(btn, bgCol, bdrCol, txtCol, txtStr, iconTex, iconTint, showOverlayLbl)
        nextRow2X = nextRow2X + btnW + 3
    end

    local orgBg    = gateBusy and { r = 118, g = 24,  b = 32,  a = 0.96 } or { r = 20, g = 52, b = 94,  a = 0.95 }
    local orgBdr   = gateBusy and { r = 255, g = 88,  b = 88,  a = 1.00 } or { r = 68, g = 162, b = 248, a = 1.00 }
    local orgTxt   = gateBusy and { r = 255, g = 235, b = 235 }           or { r = 205, g = 238, b = 255 }
    local orgTint  = gateBusy and { r = 255, g = 175, b = 175, a = 0.42 } or { r = 255, g = 255, b = 255, a = 1.00 }
    local orgLbl   = gateBusy and "■" or "整理"
    local rstBg    = { r = 78,  g = 52,  b = 14,  a = 0.95 }
    local rstBdr   = { r = 242, g = 182, b = 56,  a = 1.00 }
    local rstTxt   = { r = 255, g = 236, b = 165 }
    local lootBg   = { r = 18,  g = 76,  b = 44,  a = 0.95 }
    local lootBdr  = { r = 46,  g = 214, b = 120, a = 1.00 }
    local lootTxt  = { r = 175, g = 255, b = 205 }
    local fltBg    = fltActive and { r = 16, g = 58, b = 82, a = 0.96 }  or btnNBg
    local fltBdr   = fltActive and { r = 56, g = 216, b = 255, a = 1.00 } or btnNBdr
    local fltTxt   = fltActive and { r = 255, g = 248, b = 140 }          or { r = 148, g = 162, b = 180 }
    local fltTint  = fltActive and { r = 255, g = 255, b = 255, a = 1.00 } or { r = 195, g = 210, b = 225, a = 0.88 }
    local fltBadge = (fltActive and hitCnt > 0) and tostring(hitCnt) or ""
    local srchBg   = srchAct and { r = 14, g = 74, b = 64, a = 0.96 }   or btnNBg
    local srchBdr  = srchAct and { r = 34, g = 232, b = 196, a = 1.00 } or btnNBdr
    local srchTxt  = srchAct and { r = 255, g = 250, b = 148 }          or { r = 148, g = 162, b = 180 }
    local srchTint = srchAct and { r = 255, g = 255, b = 255, a = 1.00 } or { r = 195, g = 210, b = 225, a = 0.88 }
    local srchBdg  = (srchAct and srchCnt > 0) and tostring(srchCnt) or ""

    local isVendorOrMob = (not isRootBp) and (not isBank) and (not isCorpse)
        and (ContainerWindow.IsVendorOrMobileContainer and ContainerWindow.IsVendorOrMobileContainer(id, cDataHdr) == true)
    local isProtectedCont = false
    if (not isRootBp) and (not isBank) and (not isCorpse) and (not isVendorOrMob) and ContainerWindow.IsContainerSecuredOrProtected then
        local protFlag, hasProtOpl, isDragNest = ContainerWindow.IsContainerSecuredOrProtected(id)
        if protFlag or ((not isDragNest) and (not hasProtOpl)) then
            isProtectedCont = true
            if (not protFlag) and (not hasProtOpl) and ContainerWindow.WatchContainerProtOpl then
                ContainerWindow.WatchContainerProtOpl(id)
            end
        end
    end

    local showLoot    = (not isRootBp) and (not isBank) and (not isLocked) and (not isVendorOrMob) and (not isProtectedCont)
    local showOrg     = (not isLocked)
    local showRestock = (not isCorpse) and (not isLocked)
    local showFilter  = (not isLocked)
    local showSearch  = (not isLocked)

    PlaceRow2ActionBtn("LootAll",      showLoot,    28, lootBg, lootBdr, lootTxt, "Loot",   "ui_icon_agent_loot",     nil,     false)
    PlaceRow2ActionBtn("AgentOrg",     showOrg,     28, orgBg,  orgBdr,  orgTxt,  orgLbl,   "ui_icon_agent_organize", orgTint, gateBusy)
    PlaceRow2ActionBtn("AgentRestock", showRestock, 28, rstBg,  rstBdr,  rstTxt,  "補充",   "ui_icon_agent_restock",  nil,     false)
    PlaceRow2ActionBtn("FilterCfgBtn", showFilter,  28, fltBg,  fltBdr,  fltTxt,  fltBadge, "ui_icon_agent_filter",   fltTint, (fltBadge ~= ""))
    PlaceRow2ActionBtn("SearchBtn",    showSearch,  28, srchBg, srchBdr, srchTxt, srchBdg,  "ui_icon_map_search",     srchTint, (srchBdg ~= ""))

    -- BUG-382: Position root backpack weight readout centered inside Row 2 gap after action icons are placed
    local row2LeftEndX    = (nextRow2X > 6) and (nextRow2X - 3) or 6
    local row2RightStartX = winW - 32
    ContainerWindow.UpdateBackpackWeightDisplay(id, winW, row2LeftEndX, row2RightStartX)

    -- Freeform Shield (Active only when Art Lock is ON in 2D_Freeform mode)
    if DoesWindowNameExist(this .. "FreeformShield") then
        WindowSetShowing(this .. "FreeformShield", isLocked and hybridMode == "2D_Freeform")
    end
end

----------------------------------------------------------------
-- 4b. Root Backpack 2-Tier Split Grid & Container Scale Helpers
----------------------------------------------------------------
ContainerWindow.SCALE_MIN     = 0.70
ContainerWindow.SCALE_MAX     = 2.00
ContainerWindow.DEFAULT_SCALE = 1.00
ContainerWindow.SCALE_CHOICES = { 0.70, 0.75, 0.80, 0.85, 0.90, 0.95, 1.00, 1.20, 1.40, 1.60, 1.80, 2.00 }

local function NormalizeContainerScale(val)
    local n = tonumber(val) or ContainerWindow.DEFAULT_SCALE
    if n < ContainerWindow.SCALE_MIN then n = ContainerWindow.SCALE_MIN end
    if n > ContainerWindow.SCALE_MAX then n = ContainerWindow.SCALE_MAX end
    if n <= 1.00 then
        n = math.floor(n * 20 + 0.5) / 20
    else
        n = 1.00 + math.floor((n - 1.00) * 5 + 0.5) / 5
    end
    if n < ContainerWindow.SCALE_MIN then n = ContainerWindow.SCALE_MIN end
    if n > ContainerWindow.SCALE_MAX then n = ContainerWindow.SCALE_MAX end
    return n
end

local function ClampContainerWindowAfterScale(id)
    if not id or id == 0 then return end
    local this = "ContainerWindow_" .. tostring(id)
    if not DoesWindowNameExist(this) or not WindowGetShowing(this) then return end

    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local screenW = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x) and (SystemData.screenResolution.x / uiScale) or 1920
    local screenH = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y) and (SystemData.screenResolution.y / uiScale) or 1080
    local rawW, rawH = WindowGetDimensions(this)
    if not rawW or rawW <= 0 or not rawH or rawH <= 0 then return end

    local sx, sy = WindowGetScreenPosition(this)
    if not sx or not sy then return end

    local effScale = IsFreeformMode(id) and uiScale or ContainerWindow.GetContainerScale(id)
    local visW = rawW * (effScale / uiScale)
    local visH = rawH * (effScale / uiScale)
    local ux = sx / uiScale
    local uy = sy / uiScale
    local maxX = math.max(0, screenW - visW)
    local maxY = math.max(0, screenH - visH)
    local clampedX = math.max(0, math.min(maxX, ux))
    local clampedY = math.max(0, math.min(maxY, uy))

    if math.abs(clampedX - ux) >= 2 or math.abs(clampedY - uy) >= 2 then
        local fx = math.floor(clampedX + 0.5)
        local fy = math.floor(clampedY + 0.5)
        WindowClearAnchors(this)
        WindowAddAnchor(this, "topleft", "Root", "topleft", fx, fy)
        local info = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
        if info then
            info.appliedX = fx
            info.appliedY = fy
        end
    end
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

    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local winScale = ContainerWindow.GetContainerScale(id)
    -- BUG-480: UOSA.exe Freeform picker (0x004d7ff0) inverse-maps using InterfaceCore.scale and fixed 1.33f only;
    -- always keep parent scale at InterfaceCore.scale while in 2D_Freeform mode so hit-testing matches visuals 1:1.
    local effectiveScale = IsFreeformMode(id) and uiScale or winScale
    WindowSetScale(this, effectiveScale)

    local data = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local info = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    local capSlots = ContainerWindow.MAX_INVENTORY_SLOTS or 125
    -- BUG-575 (PB-08): Scale only actually created grid sockets and list rows instead of scanning fixed 125x6 on 5-item corpses
    local maxGrid = math.min(capSlots, math.max((data and tonumber(data.numGridSockets)) or 0, (info and tonumber(info.numGridSockets)) or 0))
    for i = 1, maxGrid do
        local sock = this .. "GridViewSocket" .. i
        if DoesWindowNameExist(sock) then
            WindowSetScale(sock, winScale)
            if DoesWindowNameExist(sock .. "Quantity") then
                WindowSetScale(sock .. "Quantity", 0.82 * winScale)
            end
            if DoesWindowNameExist(sock .. "FilterBadge") then
                WindowSetScale(sock .. "FilterBadge", 0.68 * winScale)
            end
            if DoesWindowNameExist(sock .. "ProtectMark") then
                WindowSetScale(sock .. "ProtectMark", winScale)
            end
            if DoesWindowNameExist(sock .. "BookTitleBg") then
                WindowSetScale(sock .. "BookTitleBg", winScale)
            end
            if DoesWindowNameExist(sock .. "BookTitle") then
                WindowSetScale(sock .. "BookTitle", 0.85 * winScale)
            end
        end
    end

    local listMax = math.max((data and tonumber(data.numCreatedSlots)) or 0, 0)
    local listParent = this .. "ListViewScrollChild"
    for i = 1, listMax do
        local row = listParent .. "Item" .. i
        if DoesWindowNameExist(row) then
            WindowSetScale(row, winScale)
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
    if ContainerWindow.ResyncScrollRect then
        ContainerWindow.ResyncScrollRect(id)
    end
    ClampContainerWindowAfterScale(id)
end

-- BUG-351: Unified Ctrl+MouseWheel container scaling (respects Artemis.UILock & ArtLocks[id]; plain wheel keeps scrolling)
function ContainerWindow.OnMouseWheel(x, y, delta, flags)
    local UI = Artemis and Artemis.UI
    if not UI or not UI.IsCtrlWheel or not UI.IsCtrlWheel(flags) then
        return
    end
    local actWin = SystemData.ActiveWindow and SystemData.ActiveWindow.name
    if not actWin then return end
    local topWin = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(actWin)) or actWin
    local id = tonumber(WindowGetId(topWin)) or tonumber(string.match(tostring(topWin), "^ContainerWindow_(%d+)")) or 0
    if id == 0 then return end
    if UI.IsGlobalFrameLocked and UI.IsGlobalFrameLocked() then return end
    if ContainerWindow.ArtLocks and ContainerWindow.ArtLocks[id] then return end
    if IsFreeformMode(id) then return end
    local cur = ContainerWindow.GetContainerScale(id)
    local nextScale = UI.StepChoiceValue(cur, ContainerWindow.SCALE_CHOICES, delta)
    if nextScale then
        ContainerWindow.SetContainerScale(id, nextScale)
    end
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
            ClampContainerWindowAfterScale(cid)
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

----------------------------------------------------------------
-- 4B. BUG-234: Small-Capacity Container Auto 1-Row Slim Mode (N <= 12)
--     3-Stage Hybrid Max-Items Detection (OPL -> maxSlots -> Known Name)
----------------------------------------------------------------
ContainerWindow.SMALL_CONTAINER_MAX_LIMIT = 12
ContainerWindow.DetectedMaxItems          = ContainerWindow.DetectedMaxItems or {}
ContainerWindow.PendingMaxItemsProps      = ContainerWindow.PendingMaxItemsProps or {}
ContainerWindow.KNOWN_SMALL_CONTAINERS    = {
    { pattern = "応急処置ベルト", maxItems = 1 },
    { pattern = "first aid belt", maxItems = 1 },
}

local function ExtractMaxItemsFromOPL(pData)
    local _, maxCount = ExtractContainerCountsFromOPL(pData)
    return maxCount
end

function ContainerWindow.ResolveContainerMaxItems(id)
    local numId = tonumber(id)
    if not numId or numId <= 0 then return nil end
    if ContainerWindow.IsPlayerPrimaryBackpack(numId) then return nil end
    if ContainerWindow.IsPlayerBankContainer(numId) then return nil end

    local info  = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId]
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[numId]
    if (info and info.isCorpse == true) or (cData and cData.isCorpse == true) then
        return nil
    end

    ContainerWindow.DetectedMaxItems     = ContainerWindow.DetectedMaxItems or {}
    ContainerWindow.PendingMaxItemsProps = ContainerWindow.PendingMaxItemsProps or {}

    -- Priority 1 (Primary): OPL WindowData.ItemProperties[id] Contents (~1_COUNT~/~2_MAXCOUNT~)
    local oplMax = nil
    local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[numId]
    if pData and pData.PropertiesTids and #pData.PropertiesTids > 0 then
        oplMax = ExtractMaxItemsFromOPL(pData)
        if oplMax and oplMax >= 1 then
            ContainerWindow.DetectedMaxItems[numId] = oplMax
            ContainerWindow.PendingMaxItemsProps[numId] = nil
            return oplMax
        end
    elseif WindowData and WindowData.ItemProperties and RegisterWindowData and not ContainerWindow.PendingMaxItemsProps[numId] then
        local wasReg = (WindowData.ItemProperties[numId] ~= nil)
        if not wasReg then
            pcall(RegisterWindowData, WindowData.ItemProperties.Type, numId)
        end
        local nowClk = (Interface and Interface.TimeSinceLogin) or 0
        ContainerWindow.PendingMaxItemsProps[numId] = {
            attempts       = 0,
            registeredByUs = (not wasReg),
            nextCheckAt    = nowClk + 0.15,
        }
    end

    if ContainerWindow.DetectedMaxItems[numId] then
        return ContainerWindow.DetectedMaxItems[numId]
    end

    -- Priority 2 (Secondary): WindowData.ContainerWindow[id].maxSlots (only if 1 <= maxSlots < 125)
    local rawMaxSlots = cData and tonumber(cData.maxSlots) or nil
    if rawMaxSlots and rawMaxSlots >= 1 and rawMaxSlots < 125 then
        ContainerWindow.DetectedMaxItems[numId] = math.floor(rawMaxSlots)
        return math.floor(rawMaxSlots)
    end

    -- Priority 3 (Fallback): Known small container name table (e.g. First Aid Belt -> 1)
    if cData and cData.containerName and cData.containerName ~= L"" and cData.containerName ~= "" then
        local cNameS = (Artemis and Artemis.S and Artemis.S(cData.containerName)) or ""
        if cNameS ~= "" then
            local low = string.lower(cNameS)
            for _, spec in ipairs(ContainerWindow.KNOWN_SMALL_CONTAINERS) do
                if string.find(cNameS, spec.pattern, 1, true) or string.find(low, string.lower(spec.pattern), 1, true) then
                    ContainerWindow.DetectedMaxItems[numId] = spec.maxItems
                    return spec.maxItems
                end
            end
        end
    end

    return nil
end

function ContainerWindow.GetCompactSmallLimit(id)
    local numId = tonumber(id)
    if not numId or numId <= 0 then return nil end
    if ContainerWindow.IsPlayerPrimaryBackpack(numId) then return nil end
    if ContainerWindow.IsPlayerBankContainer(numId) then return nil end

    local info  = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId]
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[numId]
    if (info and info.isCorpse == true) or (cData and cData.isCorpse == true) then
        return nil
    end

    local limit = ContainerWindow.SMALL_CONTAINER_MAX_LIMIT or 12
    local detected = ContainerWindow.ResolveContainerMaxItems(numId)
    if not detected or detected < 1 or detected > limit then
        return nil
    end

    -- Safety guard: never hide real items if server count ever exceeds detected max
    local numItems = (cData and tonumber(cData.numItems)) or 0
    local effMax = math.max(detected, numItems)
    if effMax > limit then
        return nil
    end
    return effMax
end

function ContainerWindow.UpdateSlimCapacityHint(id, winW)
    local this = "ContainerWindow_" .. tostring(id)
    local hintWin = this .. "SlimCapHint"
    if not DoesWindowNameExist(this) or not DoesWindowNameExist(hintWin) then return end

    local hybridMode = ContainerWindow.HybridModes and ContainerWindow.HybridModes[id]
    local compactMax = (hybridMode == "SA_Grid") and ContainerWindow.GetCompactSmallLimit(id) or nil
    local w = tonumber(winW)
    if not w or w <= 0 then
        local gw, _ = WindowGetDimensions(this)
        w = gw or 196
    end

    if not compactMax or compactMax > 3 then
        WindowSetShowing(hintWin, false)
        return
    end

    local startX = 8 + (compactMax * 44) + 8
    local availW = w - (startX + 6)
    if availW < 44 then
        WindowSetShowing(hintWin, false)
        return
    end

    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]
    local numItems = (cData and tonumber(cData.numItems)) or 0
    local winScale = ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(id) or 1.0
    local lblScale = 0.72 * winScale
    local lblW     = math.max(64, math.floor(availW / 0.72))
    local isEn     = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

    local mainTxt, subTxt
    local mainCol
    if compactMax == 1 then
        if numItems <= 0 then
            mainTxt = "最大 1 枠"
            subTxt  = "枠内・余白へドロップ可"
            mainCol = { r = 147, g = 197, b = 230 }
        else
            mainTxt = "満杯 (1/1)"
            subTxt  = "同種スタック補充可"
            mainCol = { r = 136, g = 240, b = 206 }
        end
    else
        mainTxt = isEn
            and string.format("%d / %d Slots", numItems, compactMax)
            or  string.format("%d / %d 枠", numItems, compactMax)
        if numItems >= compactMax then
            subTxt  = "満杯"
            mainCol = { r = 136, g = 240, b = 206 }
        else
            local rem = math.max(0, compactMax - numItems)
            subTxt  = isEn
                and string.format("%d left", rem)
                or  string.format("残り %d 枠", rem)
            mainCol = { r = 147, g = 197, b = 230 }
        end
    end

    WindowSetDimensions(hintWin, availW, 40)
    WindowClearAnchors(hintWin)
    WindowAddAnchor(hintWin, "topleft", this, "topleft", startX, 73)

    local mainWin = hintWin .. "Main"
    local subWin  = hintWin .. "Sub"
    if DoesWindowNameExist(mainWin) then
        WindowSetDimensions(mainWin, lblW, 20)
        WindowSetScale(mainWin, lblScale)
        LabelSetText(mainWin, W(mainTxt))
        LabelSetTextColor(mainWin, mainCol.r, mainCol.g, mainCol.b)
    end
    if DoesWindowNameExist(subWin) then
        WindowSetDimensions(subWin, lblW, 20)
        WindowSetScale(subWin, lblScale)
        LabelSetText(subWin, W(subTxt))
        LabelSetTextColor(subWin, 132, 152, 179)
    end

    WindowSetShowing(hintWin, true)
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
    local scale    = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local screenH  = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y and (SystemData.screenResolution.y / scale)) or 720
    local defRows  = isRootBp and ((screenH >= 900) and 6 or 4) or 4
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

    local baseA   = ContainerWindow.GetBgOpacity and ContainerWindow.GetBgOpacity() or 0.72
    local rowOdd  = { r = 10, g = 13, b = 18, a = math.max(0.35, baseA * 0.76) }
    local rowEven = { r = 18, g = 22, b = 30, a = math.max(0.42, baseA * 0.86) }
    local nameCol = { r = 236, g = 242, b = 250 }
    local parent  = this .. "ListViewScrollChild"
    for i = 1, numCreated do
        local rowName = parent .. "Item" .. i
        if DoesWindowNameExist(rowName) then
            WindowSetDimensions(rowName, rowW, 46)
            if DoesWindowNameExist(rowName .. "RowBg") then
                local rc = ((i % 2) == 1) and rowOdd or rowEven
                WindowSetTintColor(rowName .. "RowBg", rc.r, rc.g, rc.b)
                WindowSetAlpha(rowName .. "RowBg", rc.a)
                if DoesWindowNameExist(rowName .. "RowBgStripe") then
                    WindowSetShowing(rowName .. "RowBgStripe", false)
                end
            end
            if DoesWindowNameExist(rowName .. "Name") then
                LabelSetTextColor(rowName .. "Name", nameCol.r, nameCol.g, nameCol.b)
            end
            local isVis = WindowGetShowing(rowName)
            local rAlpha = WindowGetAlpha and WindowGetAlpha(rowName) or 1.0
            if ContainerWindow.ApplyItemBackGlow then
                ContainerWindow.ApplyItemBackGlow(rowName, isVis == true, rAlpha, false, rAlpha < 0.80 and rAlpha > 0.35)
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

    local baseA     = ContainerWindow.GetBgOpacity and ContainerWindow.GetBgOpacity() or 0.72
    local chrBorder = { r = 78, g = 88, b = 104, a = 0.90 }
    local chrBg     = { r = 8,  g = 10, b = 14,  a = baseA }

    if hybridMode == "2D_Freeform" then
        -- 2D Gump Background + C++ 1-dot FreeformView
        WindowSetShowing(this .. "Chrome", false)
        local freeScale = (SystemData and SystemData.FreeformInventory and SystemData.FreeformInventory.Scale) or 1.33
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
        if DoesWindowNameExist(this .. "SlimCapHint") then
            WindowSetShowing(this .. "SlimCapHint", false)
        end
        if info then info.compactMax = nil end

    elseif hybridMode == "SA_Grid" then
        -- Translucent Smoke-Black Frame + Resizable GridView with Right-Side Vertical Scrollbar (or 1-Row Slim Mode for N <= 12)
        WindowSetShowing(this .. "LegacyContainerArt", false)
        WindowSetShowing(this .. "FreeformView", false)
        WindowSetShowing(this .. "ListView", false)
        WindowSetShowing(this .. "GridView", true)
        WindowSetShowing(this .. "Chrome", true)

        local compactMax = ContainerWindow.GetCompactSmallLimit(id)
        if info then info.compactMax = compactMax end

        if DoesWindowNameExist(this .. "ResizeButton") then
            local canResize = (not compactMax) and (not ContainerWindow.SizeLocks[id]) and not (Artemis and Artemis.UILock)
            WindowSetShowing(this .. "ResizeButton", canResize)
        end
        if DoesWindowNameExist(this .. "ChromeBorder") then
            WindowSetTintColor(this .. "ChromeBorder", chrBorder.r, chrBorder.g, chrBorder.b)
            WindowSetAlpha(this .. "ChromeBorder", chrBorder.a)
        end
        if DoesWindowNameExist(this .. "ChromeBg") then
            WindowSetTintColor(this .. "ChromeBg", chrBg.r, chrBg.g, chrBg.b)
            WindowSetAlpha(this .. "ChromeBg", chrBg.a)
            if DoesWindowNameExist(this .. "ChromeBgStripe") then
                WindowSetShowing(this .. "ChromeBgStripe", false)
            end
        end

        local cols, visRows, childW, gridW, gridH
        if compactMax then
            -- BUG-234: Approved Plan A + Option 1 (1-Row Slim: exact N slots, no scrollbar, 121px height!)
            cols    = compactMax
            visRows = 1
            childW  = cols * 44
            gridW   = childW
            gridH   = 44
            winW    = math.max(196, (cols * 44) + 16)
            winH    = 44 + 77 -- 69px header/top pad + 44px single slot row + 8px bottom pad = 121px
        else
            cols, visRows = ContainerWindow.GetSavedGridDimensions(id)
            childW = cols * 44
            gridW  = childW + 16 -- 16px inside ScrollWindow on the right for the vertical scrollbar
            gridH  = visRows * 44
            if ContainerWindow.IsSplitActive(id) then
                local topRows    = ContainerWindow.GetSplitTopRows()
                local botVisRows = math.max(2, visRows - topRows)
                gridH = (topRows * 44) + (botVisRows * 44) -- 0px extra divider offset: divider sits inside the standard 2px row gap so 44px pitch matches Paperdoll 1:1!
            end
            winW = math.max(196, gridW + 12) -- 8px left pad + gridW + 4px right pad (7 cols = 336px, matching PaperdollWindow 1:1!)
            winH = gridH + 77                -- 69px top pad + gridH + 8px bottom pad
        end

        WindowSetDimensions(this, winW, winH)
        WindowClearAnchors(this .. "GridView")
        WindowAddAnchor(this .. "GridView", "topleft", this, "topleft", 8, 69)
        WindowSetDimensions(this .. "GridView", gridW, gridH)
        ContainerWindow.UpdateGridViewSockets(id, cols, gridW, gridH, false)

    elseif hybridMode == "List" then
        -- Translucent Smoke-Black Frame + Resizable Scrollable ListView with Right-Side Vertical Scrollbar
        WindowSetShowing(this .. "LegacyContainerArt", false)
        WindowSetShowing(this .. "FreeformView", false)
        WindowSetShowing(this .. "GridView", false)
        WindowSetShowing(this .. "ListView", true)
        WindowSetShowing(this .. "Chrome", true)
        if DoesWindowNameExist(this .. "GridSplitDivider") then
            WindowSetShowing(this .. "GridSplitDivider", false)
        end
        if DoesWindowNameExist(this .. "SlimCapHint") then
            WindowSetShowing(this .. "SlimCapHint", false)
        end
        if info then info.compactMax = nil end
        if DoesWindowNameExist(this .. "ResizeButton") then
            local canResize = (not ContainerWindow.SizeLocks[id]) and not (Artemis and Artemis.UILock)
            WindowSetShowing(this .. "ResizeButton", canResize)
        end
        if DoesWindowNameExist(this .. "ChromeBorder") then
            WindowSetTintColor(this .. "ChromeBorder", chrBorder.r, chrBorder.g, chrBorder.b)
            WindowSetAlpha(this .. "ChromeBorder", chrBorder.a)
        end
        if DoesWindowNameExist(this .. "ChromeBg") then
            WindowSetTintColor(this .. "ChromeBg", chrBg.r, chrBg.g, chrBg.b)
            WindowSetAlpha(this .. "ChromeBg", chrBg.a)
            if DoesWindowNameExist(this .. "ChromeBgStripe") then
                WindowSetShowing(this .. "ChromeBgStripe", false)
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

    if DoesWindowNameExist(this .. "FreeformShield") then
        WindowSetShowing(this .. "FreeformShield", (hybridMode == "2D_Freeform") and (ContainerWindow.ArtLocks[id] == true))
    end

    ContainerWindow.ApplyContainerScale(id)
    if ContainerWindow.ResyncScrollRect then
        ContainerWindow.ResyncScrollRect(id)
    end
end

----------------------------------------------------------------
-- 5. Grid & List Socket Management + Viewport Row Clipping
----------------------------------------------------------------
-- Read Container module setting with per-key fallback default (BUG-498: BackpackBlessedMark defaults to false)
function ContainerWindow.GetGridOption(key)
    local defVal = (key ~= "BackpackBlessedMark")
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        return Artemis.Settings.Get("Container", key, defVal) == true
    end
    return defVal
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

-- [BUG-060] Container-owned Translucent Smoke-Black Opacity & Item Back-Glow helpers (100% theme-independent)
function ContainerWindow.GetBgOpacity()
    local raw = nil
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        raw = Artemis.Settings.Get("Container", "ContainerBgOpacity", nil)
    end
    if raw == nil and Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
        raw = Artemis.DataStore.LoadString("Container_BgOpacity", "72")
    end
    local s = tostring(raw or "72")
    if s == "55" then return 0.55 end
    if s == "88" then return 0.88 end
    return 0.72
end

function ContainerWindow.GetItemGlowAlpha()
    local raw = nil
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        raw = Artemis.Settings.Get("Container", "ContainerItemGlow", nil)
    end
    if raw == nil and Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
        raw = Artemis.DataStore.LoadString("Container_ItemGlow", "normal")
    end
    local s = tostring(raw or "normal")
    if s == "off" then return 0.00 end
    if s == "soft" then return 0.18 end
    if s == "strong" then return 0.42 end
    return 0.28
end

function ContainerWindow.ApplyItemBackGlow(elemPrefix, hasItem, iconAlpha, isHovered, isCompleted)
    local glowWin = elemPrefix and (elemPrefix .. "GradGlow")
    if not glowWin or not DoesWindowNameExist(glowWin) then return end
    local baseG = ContainerWindow.GetItemGlowAlpha()
    if (not hasItem) or baseG <= 0.005 or (tonumber(iconAlpha) or 1.0) <= 0.30 then
        WindowSetShowing(glowWin, false)
        return
    end
    local a = baseG
    if isCompleted then
        a = a * 0.45
    end
    if isHovered then
        a = math.min(0.60, a + 0.10)
    end
    WindowSetTintColor(glowWin, 195, 208, 224)
    WindowSetAlpha(glowWin, a)
    WindowSetShowing(glowWin, true)
end

function ContainerWindow.RefreshAllOpenVisuals()
    local baseA     = ContainerWindow.GetBgOpacity()
    local chrBorder = { r = 78, g = 88, b = 104, a = 0.90 }
    local chrBg     = { r = 8,  g = 10, b = 14,  a = baseA }
    local divBgA    = math.min(0.95, baseA + 0.14)
    if not ContainerWindow.OpenContainers then return end

    for cid, info in pairs(ContainerWindow.OpenContainers) do
        local win = "ContainerWindow_" .. cid
        if DoesWindowNameExist(win) then
            local winW = WindowGetDimensions(win)
            ContainerWindow.UpdateHeaderControls(cid, winW or 324)
            if DoesWindowNameExist(win .. "ChromeBorder") then
                WindowSetTintColor(win .. "ChromeBorder", chrBorder.r, chrBorder.g, chrBorder.b)
                WindowSetAlpha(win .. "ChromeBorder", chrBorder.a)
            end
            if DoesWindowNameExist(win .. "ChromeBg") then
                WindowSetTintColor(win .. "ChromeBg", chrBg.r, chrBg.g, chrBg.b)
                WindowSetAlpha(win .. "ChromeBg", chrBg.a)
                if DoesWindowNameExist(win .. "ChromeBgStripe") then
                    WindowSetShowing(win .. "ChromeBgStripe", false)
                end
            end
            if DoesWindowNameExist(win .. "GridSplitDividerBg") then
                WindowSetTintColor(win .. "GridSplitDividerBg", 12, 15, 22)
                WindowSetAlpha(win .. "GridSplitDividerBg", divBgA)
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

function ContainerWindow.ApplyTheme()
    -- [BUG-060] All containers (Grid & List) are permanently decoupled from global 7-theme switching.
end

-- [BUG-404 / BUG-629] O(1) known container/quiver lookup shared by ClassifyItemVisualCategory & IsSubContainerOrQuiverCandidate
local KNOWN_CONTAINER_OBJTYPES = nil
local function EnsureKnownContainerObjTypes()
    if KNOWN_CONTAINER_OBJTYPES then return KNOWN_CONTAINER_OBJTYPES end
    local tbl = {
        -- Extra quiver / container types not always listed in ContainersInfo
        [11010] = true, [11011] = true, [12215] = true, [12657] = true, -- Elven / Serpent Skin / Infinity Quivers
        [9002]  = true, [9003]  = true, -- Gift Box
        [2472]  = true, [2473]  = true, [2474]  = true, [2475]  = true,
        [2476]  = true, [2477]  = true, [2482]  = true,
        [3648]  = true, [3649]  = true, [3650]  = true, [3651]  = true,
        [3701]  = true, [3702]  = true, [3705]  = true, [3706]  = true,
        [3712]  = true, [9909]  = true,
    }
    if ContainersInfo and type(ContainersInfo.Data) == "table" then
        for _, entry in pairs(ContainersInfo.Data) do
            if type(entry) == "table" and type(entry.ItemsId) == "table" then
                for _, id in ipairs(entry.ItemsId) do
                    local n = tonumber(id)
                    if n and n > 0 then
                        tbl[n] = true
                    end
                end
            end
        end
    end
    KNOWN_CONTAINER_OBJTYPES = tbl
    return tbl
end

-- [BUG-629] Bounded scalar caches for sub-container item counts & OPL-confirmed sub-containers (max 256, zero VA bloat)
local SUB_CONT_CACHE_MAX     = 256
local CONFIRMED_SUB_CONT_MAX = 256
ContainerWindow.SubContCountCache           = ContainerWindow.SubContCountCache           or {}
ContainerWindow.SubContCountCacheCount      = ContainerWindow.SubContCountCacheCount      or 0
ContainerWindow.ConfirmedSubContainers      = ContainerWindow.ConfirmedSubContainers      or {}
ContainerWindow.ConfirmedSubContainersCount = ContainerWindow.ConfirmedSubContainersCount or 0
-- [BUG-630] Sub-container-only silent OPL probe queue (serial 1-by-1, non-hover only, 0 tooltip flicker)
ContainerWindow.SilentSubContQueue          = ContainerWindow.SilentSubContQueue          or {}
ContainerWindow.SilentSubContHead           = ContainerWindow.SilentSubContHead           or 1
ContainerWindow.SilentSubContQueued         = ContainerWindow.SilentSubContQueued         or {}
ContainerWindow.SilentSubContActive         = ContainerWindow.SilentSubContActive         or nil
ContainerWindow._NextSilentProbeAt          = ContainerWindow._NextSilentProbeAt          or 0

function ContainerWindow.EnqueueSilentSubContProbe(oid, containerId, retries)
    oid = tonumber(oid) or 0
    containerId = tonumber(containerId) or 0
    if oid <= 0 or containerId <= 0 then return false end
    if ContainerWindow.SubContCountCache and ContainerWindow.SubContCountCache[oid] ~= nil then
        return false
    end
    if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[oid] ~= nil then
        return false
    end
    if not (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[containerId] ~= nil) then
        return false
    end
    ContainerWindow.SilentSubContQueued = ContainerWindow.SilentSubContQueued or {}
    if ContainerWindow.SilentSubContQueued[oid] then
        return false
    end
    if ContainerWindow.SilentSubContActive and ContainerWindow.SilentSubContActive.oid == oid then
        return false
    end
    ContainerWindow.SilentSubContQueue = ContainerWindow.SilentSubContQueue or {}
    ContainerWindow.SilentSubContQueue[#ContainerWindow.SilentSubContQueue + 1] = {
        oid         = oid,
        containerId = containerId,
        retries     = tonumber(retries) or 0,
    }
    ContainerWindow.SilentSubContQueued[oid] = true
    return true
end

function ContainerWindow.NotifySilentSubContProbeResult(oid, data)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    local act = ContainerWindow.SilentSubContActive
    if act and act.oid == oid then
        ContainerWindow.SilentSubContActive = nil
        if ContainerWindow.SilentSubContQueued then
            ContainerWindow.SilentSubContQueued[oid] = nil
        end
        ContainerWindow._NextSilentProbeAt = ((Interface and tonumber(Interface.TimeSinceLogin)) or 0) + 0.04
    end
    if ItemProperties and ItemProperties.CancelSilentOplProbe then
        ItemProperties.CancelSilentOplProbe(true)
    end
end

function ContainerWindow.CancelSilentSubContProbesForContainer(containerId)
    local targetCid = tonumber(containerId)
    local act = ContainerWindow.SilentSubContActive
    if act and (targetCid == nil or act.containerId == targetCid) then
        ContainerWindow.SilentSubContActive = nil
        if ContainerWindow.SilentSubContQueued then
            ContainerWindow.SilentSubContQueued[act.oid] = nil
        end
        if ItemProperties and ItemProperties.CancelSilentOplProbe then
            ItemProperties.CancelSilentOplProbe(true)
        end
    end
    if targetCid == nil then
        ContainerWindow.SilentSubContQueue  = {}
        ContainerWindow.SilentSubContHead   = 1
        ContainerWindow.SilentSubContQueued = {}
        return
    end
    local q = ContainerWindow.SilentSubContQueue
    local head = ContainerWindow.SilentSubContHead or 1
    if q and head <= #q then
        for i = head, #q do
            local req = q[i]
            if req and req.containerId == targetCid then
                if ContainerWindow.SilentSubContQueued then
                    ContainerWindow.SilentSubContQueued[req.oid] = nil
                end
                q[i] = nil
            end
        end
    end
end

function ContainerWindow.ProcessSilentSubContProbeQueue(now)
    now = tonumber(now) or ((Interface and tonumber(Interface.TimeSinceLogin)) or 0)
    local act = ContainerWindow.SilentSubContActive
    if act then
        local oid = act.oid
        local cid = act.containerId
        local parentOpen = (cid and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cid] ~= nil)
            and (not DoesWindowNameExist or DoesWindowNameExist("ContainerWindow_" .. cid))
        local alreadyDone = (ContainerWindow.SubContCountCache and ContainerWindow.SubContCountCache[oid] ~= nil)
            or (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[oid] ~= nil)
        if (not parentOpen) or alreadyDone then
            ContainerWindow.SilentSubContActive = nil
            if ContainerWindow.SilentSubContQueued then
                ContainerWindow.SilentSubContQueued[oid] = nil
            end
            if ItemProperties and ItemProperties.CancelSilentOplProbe then
                ItemProperties.CancelSilentOplProbe(true)
            end
            ContainerWindow._NextSilentProbeAt = now + 0.04
        elseif ItemProperties and (tonumber(ItemProperties._SilentOplProbeId) or 0) ~= oid then
            -- Yielded cleanly to user hover; re-queue if under retry cap so it resumes once user hover ends
            ContainerWindow.SilentSubContActive = nil
            if ContainerWindow.SilentSubContQueued then
                ContainerWindow.SilentSubContQueued[oid] = nil
            end
            if (act.retries or 0) < 2 then
                ContainerWindow.EnqueueSilentSubContProbe(oid, cid, (act.retries or 0) + 1)
            end
        elseif (now - (act.startedAt or 0)) >= 0.65 then
            -- Timeout guard -> restore CurrentHover=0 and retry up to 2 times
            ContainerWindow.SilentSubContActive = nil
            if ContainerWindow.SilentSubContQueued then
                ContainerWindow.SilentSubContQueued[oid] = nil
            end
            if ItemProperties and ItemProperties.CancelSilentOplProbe then
                ItemProperties.CancelSilentOplProbe(true)
            end
            if (act.retries or 0) < 2 then
                ContainerWindow.EnqueueSilentSubContProbe(oid, cid, (act.retries or 0) + 1)
            end
            ContainerWindow._NextSilentProbeAt = now + 0.06
        end
    end

    if not ContainerWindow.SilentSubContActive
        and ItemProperties and ItemProperties.IsUserHoverBusy and ItemProperties.StartSilentOplProbe
        and now >= (ContainerWindow._NextSilentProbeAt or 0)
        and not ItemProperties.IsUserHoverBusy()
    then
        local q = ContainerWindow.SilentSubContQueue
        local head = ContainerWindow.SilentSubContHead or 1
        while q and head <= #q do
            local req = q[head]
            q[head] = nil
            head = head + 1
            if req and req.oid and req.containerId then
                local oid = req.oid
                local cid = req.containerId
                local parentOpen = (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cid] ~= nil)
                    and (not DoesWindowNameExist or DoesWindowNameExist("ContainerWindow_" .. cid))
                local alreadyDone = (ContainerWindow.SubContCountCache and ContainerWindow.SubContCountCache[oid] ~= nil)
                    or (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[oid] ~= nil)
                if parentOpen and not alreadyDone then
                    if ItemProperties.StartSilentOplProbe(oid) then
                        ContainerWindow.SilentSubContActive = {
                            oid         = oid,
                            containerId = cid,
                            startedAt   = now,
                            retries     = req.retries or 0,
                        }
                        break
                    else
                        head = head - 1
                        q[head] = req
                        break
                    end
                elseif ContainerWindow.SilentSubContQueued then
                    ContainerWindow.SilentSubContQueued[oid] = nil
                end
            end
        end
        if not q or head > #q then
            ContainerWindow.SilentSubContQueue = {}
            ContainerWindow.SilentSubContHead  = 1
        else
            ContainerWindow.SilentSubContHead = head
        end
    end
end

function ContainerWindow.SetSubContCountCacheEntry(oid, entry)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    ContainerWindow.SubContCountCache = ContainerWindow.SubContCountCache or {}
    local existed = (ContainerWindow.SubContCountCache[oid] ~= nil)
    if entry == nil then
        if existed then
            ContainerWindow.SubContCountCache[oid] = nil
            ContainerWindow.SubContCountCacheCount = math.max(0, (ContainerWindow.SubContCountCacheCount or 1) - 1)
        end
        return
    end
    ContainerWindow.SubContCountCache[oid] = {
        count = entry.count,
        text  = entry.text,
        kind  = entry.kind,
        at    = entry.at or ((Interface and tonumber(Interface.TimeSinceLogin)) or 0),
    }
    if not existed then
        ContainerWindow.SubContCountCacheCount = (ContainerWindow.SubContCountCacheCount or 0) + 1
        if ContainerWindow.SubContCountCacheCount > SUB_CONT_CACHE_MAX then
            local evictCandidates = {}
            local fallbackCandidates = {}
            local openConts = ContainerWindow.OpenContainers or {}
            local locMap    = ContainerWindow.ItemLocationMap or {}
            local totalLive = 0
            for k, v in pairs(ContainerWindow.SubContCountCache) do
                totalLive = totalLive + 1
                local loc = locMap[k]
                local inOpen = (openConts[k] ~= nil) or (loc and loc.containerId and openConts[loc.containerId] ~= nil)
                local atVal = (type(v) == "table" and tonumber(v.at)) or 0
                if not inOpen and not (DoesPlayerHaveItem and DoesPlayerHaveItem(k) == true) then
                    evictCandidates[#evictCandidates + 1] = { id = k, at = atVal }
                elseif not inOpen then
                    fallbackCandidates[#fallbackCandidates + 1] = { id = k, at = atVal }
                end
            end
            ContainerWindow.SubContCountCacheCount = totalLive
            if totalLive > SUB_CONT_CACHE_MAX then
                local needEvict = totalLive - math.floor(SUB_CONT_CACHE_MAX * 0.75)
                if #evictCandidates > 1 then
                    table.sort(evictCandidates, function(a, b) return a.at < b.at end)
                end
                for i = 1, math.min(needEvict, #evictCandidates) do
                    ContainerWindow.SubContCountCache[evictCandidates[i].id] = nil
                    totalLive = totalLive - 1
                    needEvict = needEvict - 1
                end
                if needEvict > 0 and #fallbackCandidates > 0 then
                    if #fallbackCandidates > 1 then
                        table.sort(fallbackCandidates, function(a, b) return a.at < b.at end)
                    end
                    for i = 1, math.min(needEvict, #fallbackCandidates) do
                        ContainerWindow.SubContCountCache[fallbackCandidates[i].id] = nil
                        totalLive = totalLive - 1
                    end
                end
                ContainerWindow.SubContCountCacheCount = totalLive
            end
        end
    end
end

function ContainerWindow.MarkConfirmedSubContainer(oid)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    ContainerWindow.ConfirmedSubContainers = ContainerWindow.ConfirmedSubContainers or {}
    local existed = (ContainerWindow.ConfirmedSubContainers[oid] ~= nil)
    ContainerWindow.ConfirmedSubContainers[oid] = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    if not existed then
        ContainerWindow.ConfirmedSubContainersCount = (ContainerWindow.ConfirmedSubContainersCount or 0) + 1
        if ContainerWindow.ConfirmedSubContainersCount > CONFIRMED_SUB_CONT_MAX then
            local cands = {}
            local openConts = ContainerWindow.OpenContainers or {}
            local locMap    = ContainerWindow.ItemLocationMap or {}
            local totalLive = 0
            for k, atVal in pairs(ContainerWindow.ConfirmedSubContainers) do
                totalLive = totalLive + 1
                local loc = locMap[k]
                local inOpen = (openConts[k] ~= nil) or (loc and loc.containerId and openConts[loc.containerId] ~= nil)
                if not inOpen then
                    cands[#cands + 1] = { id = k, at = tonumber(atVal) or 0 }
                end
            end
            ContainerWindow.ConfirmedSubContainersCount = totalLive
            if totalLive > CONFIRMED_SUB_CONT_MAX and #cands > 0 then
                table.sort(cands, function(a, b) return a.at < b.at end)
                local needEvict = totalLive - math.floor(CONFIRMED_SUB_CONT_MAX * 0.75)
                for i = 1, math.min(needEvict, #cands) do
                    ContainerWindow.ConfirmedSubContainers[cands[i].id] = nil
                    totalLive = totalLive - 1
                end
                ContainerWindow.ConfirmedSubContainersCount = totalLive
            end
        end
    end
end

-- [BUG-629] Helper: distinguish genuine multi-line OPL from 0-line shell / 1-line name-only stub OPL
local function IsCompleteSubContProps(pData)
    if type(pData) ~= "table" then return false end
    local tidsN = (type(pData.PropertiesTids) == "table") and #pData.PropertiesTids or 0
    local listN = (type(pData.PropertiesList) == "table") and #pData.PropertiesList or 0
    return (tidsN >= 2) or (listN >= 2)
end

-- [BUG-629] Helper: safely release ItemProperties registration only when not hovered, pinned, or in-flight
local function SafeReleaseSubContProp(oid)
    oid = tonumber(oid) or 0
    if oid <= 0 then return false end
    if not (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid] and UnregisterWindowData) then
        return false
    end
    if WindowData.ItemProperties.CurrentHover == oid then
        return false
    end
    local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(oid))
        or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[oid] ~= nil)
        or (ContainerWindow.ChargeInFlight and ContainerWindow.ChargeInFlight[oid] ~= nil)
    if isPinned then
        return false
    end
    pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
    return true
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
    local oid     = tonumber(objectId or item.objectId) or 0
    -- [BUG-629] Decode UOSA wstring properly via Artemis.S / WStringToString (tostring(wstring) breaks Japanese keywords!)
    local rawName = ""
    if item.name and item.name ~= L"" then
        if type(item.name) == "string" then
            rawName = item.name
        else
            rawName = (Artemis and Artemis.S and Artemis.S(item.name))
                or (WStringToString and WStringToString(item.name))
                or ""
        end
    end
    local lowName = (rawName ~= "") and string.lower(rawName) or ""

    -- 1. Gold / Currency / Gems
    if objType == 3821 or objType == 3824 or objType == 5359 or (objType >= 3855 and objType <= 3888) then
        return "gold"
    end
    if string.find(rawName, "ゴールド", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "小切手", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "Gold", 1, true) or string.find(rawName, "Check", 1, true) then
        return "gold"
    end

    -- 2. Sub-Containers / Bags / Pouches / Boxes (Confirmed OPL + full ContainersInfo.Data + JP/EN keywords)
    if oid > 0 and ContainerWindow.ConfirmedSubContainers and ContainerWindow.ConfirmedSubContainers[oid] then
        return "container"
    end
    if objType > 0 and EnsureKnownContainerObjTypes()[objType] then
        return "container"
    end
    if string.find(rawName, "バッグ", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "ポーチ", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "バックパック", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "袋", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "チェスト", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "木箱", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "宝箱", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "ボックス", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "サッチェル", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "トランク", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "かご", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "バスケット", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "クレート", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "樽", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "たんす", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "キャビネット", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "金庫", 1, true) -- loc-skip:opl-match
        or string.find(lowName, "bag", 1, true)
        or string.find(lowName, "pouch", 1, true)
        or string.find(lowName, "backpack", 1, true)
        or string.find(lowName, "box", 1, true)
        or string.find(lowName, "chest", 1, true)
        or string.find(lowName, "satchel", 1, true)
        or string.find(lowName, "trunk", 1, true)
        or string.find(lowName, "basket", 1, true)
        or string.find(lowName, "crate", 1, true)
        or string.find(lowName, "keg", 1, true)
        or string.find(lowName, "barrel", 1, true)
        or string.find(lowName, "cabinet", 1, true)
        or string.find(lowName, "strongbox", 1, true)
        or string.find(lowName, "armoire", 1, true) then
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
    if string.find(rawName, "ポーション", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "包帯", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "スクロール", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "ブック", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "本", 1, true) -- loc-skip:opl-match
        or string.find(rawName, "Potion", 1, true)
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

-- [BUG-564] Loot Bag dedicated slot frame/background/bottom LOOT band 3-color palettes (Default: "purple")
ContainerWindow.LOOT_BAG_COLOR_PALETTES = {
    purple = {
        bdr    = { r = 184, g = 110, b = 255 }, -- #B86EFF Royal Purple
        bg     = { r = 44,  g = 22,  b = 68  }, -- #2C1644
        bandBg = { r = 18,  g = 10,  b = 28  },
        text   = { r = 234, g = 210, b = 255 },
    },
    blue = {
        bdr    = { r = 82,  g = 156, b = 255 }, -- #529CFF Royal Blue
        bg     = { r = 16,  g = 36,  b = 74  }, -- #10244A
        bandBg = { r = 8,   g = 16,  b = 32  },
        text   = { r = 198, g = 228, b = 255 },
    },
    ruby = {
        bdr    = { r = 235, g = 92,  b = 118 }, -- #EB5C76 Ruby Red
        bg     = { r = 62,  g = 18,  b = 28  }, -- #3E121C
        bandBg = { r = 28,  g = 10,  b = 14  },
        text   = { r = 255, g = 210, b = 220 },
    },
}

function ContainerWindow.GetLootBagHighlightPalette(colorKey)
    local key = colorKey
    if key == nil then
        if Artemis and Artemis.Settings and Artemis.Settings.Get then
            key = Artemis.Settings.Get("Container", "LootBagHighlightColor", "purple")
        end
        if key == nil and Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
            key = Artemis.DataStore.LoadString("Container_LootBagHighlightColor", "purple")
        end
    end
    local s = tostring(key or "purple")
    return ContainerWindow.LOOT_BAG_COLOR_PALETTES[s] or ContainerWindow.LOOT_BAG_COLOR_PALETTES.purple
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

    -- [BUG-060] Fixed Translucent Smoke-Black Grid Palette (decoupled from 7-theme switcher)
    local baseA  = ContainerWindow.GetBgOpacity and ContainerWindow.GetBgOpacity() or 0.72
    local empBdr = { r = 54,  g = 62,  b = 76,  a = 0.72 }
    local empBg  = { r = 6,   g = 8,   b = 12,  a = math.max(0.28, baseA * 0.62) }
    local occBdr = { r = 84,  g = 96,  b = 116, a = 0.86 }
    local occBg  = { r = 12,  g = 15,  b = 20,  a = math.min(0.92, baseA * 0.95) }
    local hovBdr = { r = 125, g = 240, b = 255, a = 1.00 }
    local hovBg  = { r = 26,  g = 44,  b = 62,  a = math.min(0.94, baseA + 0.12) }
    local uniBdr = { r = 74,  g = 84,  b = 100, a = 0.82 }
    local uniBg  = { r = 10,  g = 13,  b = 18,  a = math.min(0.88, baseA * 0.85) }

    local hasItem = (item ~= nil and objectId ~= nil and objectId ~= 0)
    local lootBoxId = tonumber(Interface and Interface.LootBoxID) or 0
    local isLootBag = (hasItem and lootBoxId > 0 and objectId == lootBoxId)
    local lootPal   = isLootBag and ContainerWindow.GetLootBagHighlightPalette() or nil
    local br, bg, bb, ba
    local sr, sg, sb, sa

    if isHovered and optHover then
        -- [3] Hover Spotlight Feedback
        if hasItem then
            br, bg, bb, ba = hovBdr.r, hovBdr.g, hovBdr.b, 1.00
            sr, sg, sb, sa = hovBg.r, hovBg.g, hovBg.b, (isTransparent2D and 0.68 or hovBg.a)
        else
            br, bg, bb, ba = occBdr.r, occBdr.g, occBdr.b, 0.82
            sr, sg, sb, sa = uniBg.r, uniBg.g, uniBg.b, (isTransparent2D and 0.40 or uniBg.a)
        end
    elseif not hasItem then
        -- [1] Empty Slot
        if optContrast then
            if isTransparent2D then
                br, bg, bb, ba = 64, 56, 44, 0.26
                sr, sg, sb, sa = 8, 10, 14, 0.18
            else
                br, bg, bb, ba = empBdr.r, empBdr.g, empBdr.b, empBdr.a
                sr, sg, sb, sa = empBg.r, empBg.g, empBg.b, empBg.a
            end
        else
            if isTransparent2D then
                br, bg, bb, ba = 190, 165, 120, 0.35
                sr, sg, sb, sa = 14, 16, 22, 0.28
            else
                br, bg, bb, ba = uniBdr.r, uniBdr.g, uniBdr.b, uniBdr.a
                sr, sg, sb, sa = uniBg.r, uniBg.g, uniBg.b, uniBg.a
            end
        end
    elseif optNew and ContainerWindow.NewItems and ContainerWindow.NewItems[objectId] then
        -- [4] NEW Item Highlight (Vibrant Neon Mint/Emerald until inspected)
        br, bg, bb, ba = 64, 255, 158, 1.00
        sr, sg, sb, sa = 14, 52, 36, (isTransparent2D and 0.64 or occBg.a)
    elseif isLootBag and lootPal then
        -- [BUG-564] Dedicated Loot Bag slot frame & background (always distinct from amber container / NEW green / hover cyan)
        br, bg, bb, ba = lootPal.bdr.r, lootPal.bdr.g, lootPal.bdr.b, 0.96
        sr, sg, sb, sa = lootPal.bg.r, lootPal.bg.g, lootPal.bg.b, (isTransparent2D and 0.62 or occBg.a)
    elseif optCatColors then
        -- BUG-070: Highlight only nested sub-containers (bags/pouches/boxes/chests) with amber border
        -- (Avoids color collision with Container Loot Filter gold/cyan/purple highlights)
        local cat = ContainerWindow.ClassifyItemVisualCategory(item, objectId)
        local occBgAlpha = isTransparent2D and 0.52 or occBg.a
        if cat == "container" then
            br, bg, bb, ba = 230, 142, 56, 0.94
            sr, sg, sb, sa = math.floor(230 * 0.22), math.floor(142 * 0.22), math.floor(56 * 0.22), occBgAlpha
        else
            br, bg, bb, ba = occBdr.r, occBdr.g, occBdr.b, occBdr.a
            sr, sg, sb, sa = occBg.r, occBg.g, occBg.b, occBgAlpha
        end
    else
        if optContrast then
            br, bg, bb, ba = occBdr.r, occBdr.g, occBdr.b, occBdr.a
            sr, sg, sb, sa = occBg.r, occBg.g, occBg.b, (isTransparent2D and 0.50 or occBg.a)
        else
            if isTransparent2D then
                br, bg, bb, ba = 190, 165, 120, 0.35
                sr, sg, sb, sa = 14, 16, 22, 0.28
            else
                br, bg, bb, ba = uniBdr.r, uniBdr.g, uniBdr.b, uniBdr.a
                sr, sg, sb, sa = uniBg.r, uniBg.g, uniBg.b, uniBg.a
            end
        end
    end

    -- [5] Container Search (priority when active / BUG-268) & Loot Filter Visual Layer
    local csMod  = Artemis and Artemis.ContainerSearch
    local cfMod  = Artemis and Artemis.ContainerFilter
    local fltRes = nil
    if hasItem and csMod and csMod.IsActiveForContainer and csMod.IsActiveForContainer(containerId) and csMod.EvaluateSlot then
        fltRes = csMod.EvaluateSlot(containerId, objectId, item)
    elseif hasItem and cfMod and cfMod.EvaluateSlot then
        fltRes = cfMod.EvaluateSlot(containerId, objectId, item)
    end

    local showGlow  = false
    local showBadge = false
    local iconAlpha = 1.0

    if fltRes then
        if fltRes.matched then
            showGlow  = true
            showBadge = (fltRes.badgeW ~= nil and fltRes.badgeW ~= L"")
            if not isHovered then
                br, bg, bb, ba = fltRes.r, fltRes.g, fltRes.b, 1.00
                sr = math.floor(fltRes.r * 0.22)
                sg = math.floor(fltRes.g * 0.22)
                sb = math.floor(fltRes.b * 0.22)
                sa = isTransparent2D and 0.68 or occBg.a
            end
        elseif not fltRes.pending and fltRes.dimmed == true and not isHovered then
            iconAlpha = 0.24
            br, bg, bb, ba = empBdr.r, empBdr.g, empBdr.b, 0.26
            sr, sg, sb, sa = empBg.r, empBg.g, empBg.b, (isTransparent2D and 0.14 or math.max(0.24, baseA * 0.50))
            if fltRes.excluded and fltRes.badgeW and fltRes.badgeW ~= L"" then
                showBadge = true
            end
        end
    end

    -- [5a] BUG-492: Rare Item Discovery Alert 30s Temporary Special Highlight (Plan A: works even if Loot Filter is OFF)
    local rdaMod = Artemis and Artemis.RareDropAlert
    local rdaHi  = (hasItem and rdaMod and rdaMod.GetSlotHighlight)
        and rdaMod.GetSlotHighlight(containerId, objectId) or nil
    if rdaHi then
        showGlow  = true
        showBadge = true
        iconAlpha = 1.0
        if not isHovered then
            br, bg, bb, ba = rdaHi.r, rdaHi.g, rdaHi.b, 1.00
            sr = math.floor(rdaHi.r * 0.28)
            sg = math.floor(rdaHi.g * 0.22)
            sb = math.floor(rdaHi.b * 0.28)
            sa = isTransparent2D and 0.76 or occBg.a
        end
    end

    -- [5b] TreasureHuntNavi Map / Nest / SOS Slot Highlight (Active when ContainerFilter & RareDropAlert are not matched)
    local thnMod   = Artemis and Artemis.TreasureHuntNavi
    local thnStyle = (not rdaHi and not (fltRes and fltRes.matched) and hasItem and thnMod and thnMod.GetContainerItemStyle)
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
        if not isHovered and thnStyle.bgColor then
            sr = thnStyle.bgColor.r or sr
            sg = thnStyle.bgColor.g or sg
            sb = thnStyle.bgColor.b or sb
            sa = isTransparent2D and 0.55 or occBg.a
        end
        if thnStyle.state == "completed" then
            iconAlpha = 0.62
        end
    end

    -- [BUG-060] Neutral radial back-glow behind item icons (dark/black item silhouette clarity)
    if ContainerWindow.ApplyItemBackGlow then
        ContainerWindow.ApplyItemBackGlow(socketName, hasItem, iconAlpha, (isHovered and optHover), (thnStyle and thnStyle.state == "completed"))
    end

    local glowWin  = socketName .. "FilterGlow"
    local badgeWin = socketName .. "FilterBadge"
    if DoesWindowNameExist(glowWin) then
        WindowSetShowing(glowWin, showGlow)
        if showGlow and (rdaHi or fltRes) then
            local gr = (rdaHi and rdaHi.r) or (fltRes and fltRes.r) or 255
            local gg = (rdaHi and rdaHi.g) or (fltRes and fltRes.g) or 212
            local gb = (rdaHi and rdaHi.b) or (fltRes and fltRes.b) or 52
            local edges = { "T", "B", "L", "R" }
            for e = 1, 4 do
                local ew = glowWin .. edges[e]
                if DoesWindowNameExist(ew) then
                    WindowSetTintColor(ew, gr, gg, gb)
                    WindowSetAlpha(ew, 0.98)
                end
            end
        end
    end
    if DoesWindowNameExist(badgeWin) then
        WindowSetShowing(badgeWin, showBadge)
        if showBadge and rdaHi then
            local winScale = ContainerWindow.GetContainerScale(containerId)
            WindowSetScale(badgeWin, 0.68 * winScale)
            LabelSetText(badgeWin, rdaHi.badgeW or W("★RARE"))
            LabelSetTextColor(badgeWin, rdaHi.r, rdaHi.g, rdaHi.b)
        elseif showBadge and fltRes and fltRes.matched then
            local winScale = ContainerWindow.GetContainerScale(containerId)
            WindowSetScale(badgeWin, 0.68 * winScale)
            LabelSetText(badgeWin, fltRes.badgeW)
            LabelSetTextColor(badgeWin, fltRes.r, fltRes.g, fltRes.b)
        elseif showBadge and fltRes and fltRes.excluded and fltRes.badgeW then
            local winScale = ContainerWindow.GetContainerScale(containerId)
            WindowSetScale(badgeWin, 0.68 * winScale)
            LabelSetText(badgeWin, fltRes.badgeW)
            LabelSetTextColor(badgeWin, 138, 150, 168)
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

    -- [BUG-555 / BUG-564] Bottom band: Loot Bag ("LOOT" in palette color) or Runebook / Runic Atlas title
    local bookTitleBgWin  = socketName .. "BookTitleBg"
    local bookTitleLblWin = socketName .. "BookTitle"
    local showBookTitle   = false
    if DoesWindowNameExist(bookTitleLblWin) then
        if isLootBag and lootPal then
            local winScale = ContainerWindow.GetContainerScale(containerId)
            if DoesWindowNameExist(bookTitleBgWin) then
                WindowSetTintColor(bookTitleBgWin, lootPal.bandBg.r, lootPal.bandBg.g, lootPal.bandBg.b)
                WindowSetAlpha(bookTitleBgWin, 0.82 * iconAlpha)
                WindowSetScale(bookTitleBgWin, winScale)
                WindowSetShowing(bookTitleBgWin, true)
            end
            WindowSetDimensions(bookTitleLblWin, 44, 15)
            WindowSetScale(bookTitleLblWin, 0.85 * winScale)
            LabelSetText(bookTitleLblWin, L"LOOT")
            LabelSetTextColor(bookTitleLblWin, lootPal.text.r, lootPal.text.g, lootPal.text.b)
            WindowSetAlpha(bookTitleLblWin, iconAlpha)
            WindowSetShowing(bookTitleLblWin, true)
            showBookTitle = true
        else
            local bookTitleW = nil
            if hasItem and containerId and containerId ~= 0
                and ContainerWindow.GetGridOption("GridBookTitles")
                and ContainerWindow.IsBookTitleTargetItem
                and ContainerWindow.IsBookTitleTargetItem(item)
                and ContainerWindow.GetItemBookTitle
            then
                bookTitleW = ContainerWindow.GetItemBookTitle(objectId, item, containerId)
            end
            if bookTitleW and bookTitleW ~= L"" then
                local winScale = ContainerWindow.GetContainerScale(containerId)
                if DoesWindowNameExist(bookTitleBgWin) then
                    WindowSetTintColor(bookTitleBgWin, 6, 8, 14)
                    WindowSetAlpha(bookTitleBgWin, 0.78 * iconAlpha)
                    WindowSetScale(bookTitleBgWin, winScale)
                    WindowSetShowing(bookTitleBgWin, true)
                end
                WindowSetDimensions(bookTitleLblWin, 44, 15)
                WindowSetScale(bookTitleLblWin, 0.85 * winScale)
                LabelSetText(bookTitleLblWin, bookTitleW)
                -- [BUG-556] One-time C++ LabelGetTextDimensions clamp (logical <= 44px => 37.4px at 0.85 scale <= 40px inner slot)
                local btCache = ContainerWindow.BookTitleCache and ContainerWindow.BookTitleCache[objectId]
                if (not btCache or not btCache.measuredFitted) and LabelGetTextDimensions and wstring and wstring.len and wstring.sub then
                    local fittedW = bookTitleW
                    local rawDim = tonumber((LabelGetTextDimensions(bookTitleLblWin))) or 0
                    if rawDim > 44 then
                        local curLen = wstring.len(fittedW) or 0
                        while curLen > 1 and rawDim > 44 do
                            curLen = curLen - 1
                            fittedW = wstring.sub(fittedW, 1, curLen)
                            LabelSetText(bookTitleLblWin, fittedW)
                            rawDim = tonumber((LabelGetTextDimensions(bookTitleLblWin))) or 0
                        end
                    end
                    bookTitleW = fittedW
                    if btCache then
                        btCache.titleW = fittedW
                        btCache.measuredFitted = true
                    end
                end
                LabelSetTextColor(bookTitleLblWin, 245, 248, 255)
                WindowSetAlpha(bookTitleLblWin, iconAlpha)
                WindowSetShowing(bookTitleLblWin, true)
                showBookTitle = true
            else
                if DoesWindowNameExist(bookTitleBgWin) then
                    WindowSetShowing(bookTitleBgWin, false)
                end
                WindowSetShowing(bookTitleLblWin, false)
            end
        end
    end

    -- [BUG-564] Shift $parentQuantity to top-left while bottom LOOT band is shown (prevent overlap with "0"/"14")
    local qtyAnchorWin = socketName .. "Quantity"
    if containerId and containerId ~= 0 and DoesWindowNameExist(qtyAnchorWin) then
        ContainerWindow._QuantityTopLeft = ContainerWindow._QuantityTopLeft or {}
        local qPosMap = ContainerWindow._QuantityTopLeft[containerId]
        local wasTopLeft = (qPosMap and qPosMap[gridIndex] == true)
        local wantTopLeft = (isLootBag == true)
        if wantTopLeft and not wasTopLeft then
            WindowClearAnchors(qtyAnchorWin)
            WindowAddAnchor(qtyAnchorWin, "topleft", socketName, "topleft", 2, 1)
            if not qPosMap then
                qPosMap = {}
                ContainerWindow._QuantityTopLeft[containerId] = qPosMap
            end
            qPosMap[gridIndex] = true
        elseif (not wantTopLeft) and wasTopLeft then
            WindowClearAnchors(qtyAnchorWin)
            WindowAddAnchor(qtyAnchorWin, "bottomleft", socketName, "bottomleft", 2, -1)
            qPosMap[gridIndex] = nil
        end
    end

    -- [BUG-496] Backpack (incl. sub-bags) Insured / Blessed bottom-right badge matching Paperdoll mark
    -- [BUG-555] When a book title band is visible on the bottom edge, shift ProtectMark to top-right to avoid overlap
    local markWin = socketName .. "ProtectMark"
    if DoesWindowNameExist(markWin) then
        local showMark = false
        if hasItem and containerId and containerId ~= 0
            and ContainerWindow.IsInPlayerBackpackHierarchy
            and ContainerWindow.IsInPlayerBackpackHierarchy(containerId)
        then
            local optInsured = ContainerWindow.GetGridOption("BackpackInsuredMark")
            local optBlessed = ContainerWindow.GetGridOption("BackpackBlessedMark")
            if optInsured or optBlessed then
                local pMeta = ContainerWindow.GetItemProtectionMark
                    and ContainerWindow.GetItemProtectionMark(objectId, item, containerId)
                    or nil
                if pMeta and not pMeta.isCursed then
                    local winScale = ContainerWindow.GetContainerScale(containerId)
                    if optInsured and pMeta.isInsured then
                        DynamicImageSetTexture(markWin, "ui_icon_pd_insured", 0, 0)
                        WindowSetTintColor(markWin, 255, 255, 255)
                        WindowSetAlpha(markWin, iconAlpha)
                        WindowSetScale(markWin, winScale)
                        showMark = true
                    elseif optBlessed and pMeta.isBlessed then
                        DynamicImageSetTexture(markWin, "ui_icon_pd_insured", 0, 0)
                        WindowSetTintColor(markWin, 150, 240, 255)
                        WindowSetAlpha(markWin, iconAlpha)
                        WindowSetScale(markWin, winScale)
                        showMark = true
                    end
                end
            end
        end
        if containerId and containerId ~= 0 then
            ContainerWindow._ProtectMarkTopRight = ContainerWindow._ProtectMarkTopRight or {}
            local cPosMap = ContainerWindow._ProtectMarkTopRight[containerId]
            local wasTopRight = (cPosMap and cPosMap[gridIndex] == true)
            local wantTopRight = (showMark and showBookTitle)
            if wantTopRight and not wasTopRight then
                WindowClearAnchors(markWin)
                WindowAddAnchor(markWin, "topright", socketName, "topright", -1, 1)
                if not cPosMap then
                    cPosMap = {}
                    ContainerWindow._ProtectMarkTopRight[containerId] = cPosMap
                end
                cPosMap[gridIndex] = true
            elseif (not wantTopRight) and wasTopRight then
                WindowClearAnchors(markWin)
                WindowAddAnchor(markWin, "bottomright", socketName, "bottomright", -1, -1)
                cPosMap[gridIndex] = nil
            end
        end
        WindowSetShowing(markWin, showMark)
    end

    if DoesWindowNameExist(borderWin) then
        WindowSetTintColor(borderWin, br, bg, bb)
        WindowSetAlpha(borderWin, ba)
    end
    if DoesWindowNameExist(bgWin) then
        WindowSetTintColor(bgWin, sr, sg, sb)
        WindowSetAlpha(bgWin, sa)
        if DoesWindowNameExist(bgWin .. "Stripe") then
            WindowSetShowing(bgWin .. "Stripe", false)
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
        if DoesWindowNameExist(socketName .. "ProtectMark") then
            WindowSetScale(socketName .. "ProtectMark", winScale)
            WindowSetShowing(socketName .. "ProtectMark", false)
        end
        if DoesWindowNameExist(socketName .. "BookTitleBg") then
            WindowSetScale(socketName .. "BookTitleBg", winScale)
            WindowSetShowing(socketName .. "BookTitleBg", false)
        end
        if DoesWindowNameExist(socketName .. "BookTitle") then
            WindowSetScale(socketName .. "BookTitle", 0.85 * winScale)
            WindowSetShowing(socketName .. "BookTitle", false)
        end
        ContainerWindow.ApplySlotVisualState(dialog, i, nil, 0, false)

        if DoesWindowNameExist(socketName .. "IconMulti") then
            WindowSetShowing(socketName .. "IconMulti", false)
        end
        WindowSetShowing(socketName, false)
    end
end

-- [BUG-464] Monotonic scroll row calculation with 1px top/bottom snap (replaces oscillating +/-1 inversion)
local function CalcScrollStartRow(scrollOff, maxOff, maxScrollRows)
    if maxScrollRows <= 0 or maxOff <= 0 then
        return 0
    end
    if scrollOff <= 1.0 then
        return 0
    end
    if scrollOff >= (maxOff - 1.0) then
        return maxScrollRows
    end
    local r = math.floor((scrollOff / maxOff) * maxScrollRows + 0.5)
    if r < 0 then r = 0 end
    if r > maxScrollRows then r = maxScrollRows end
    return r
end

-- [BUG-464] Probe actual ScrollWindowGetOffset ceiling (under scale != 1.0, C++ may clamp ScrollWindow offset
-- while VerticalScrollbarGetMaxScrollPosition still reports unscaled rawMax). Caller guards Scrolling() re-entry.
local function ProbeEffectiveMaxOff(viewName, sbName, restoreOff)
    local rawMax = (sbName and DoesWindowNameExist(sbName) and (tonumber(VerticalScrollbarGetMaxScrollPosition(sbName)) or 0)) or 0
    if rawMax <= 0 then
        return 0, 0
    end
    local curOff = (restoreOff ~= nil) and (tonumber(restoreOff) or 0) or (tonumber(ScrollWindowGetOffset(viewName)) or 0)
    ScrollWindowSetOffset(viewName, rawMax)
    local probedMax = tonumber(ScrollWindowGetOffset(viewName)) or rawMax
    if probedMax <= 0 then
        probedMax = rawMax
    end
    local effMax = math.min(rawMax, probedMax)
    if curOff > effMax then curOff = effMax end
    if curOff < 0 then curOff = 0 end
    ScrollWindowSetOffset(viewName, curOff)
    return effMax, rawMax
end

local function ResolveScrollDenom(scrollOff, isFromEvent, rawMax, state)
    if rawMax <= 0 then return 0 end
    local effMax = (state and state.rawMaxOff == rawMax and tonumber(state.effectiveMaxOff)) or rawMax
    if effMax <= 0 or effMax > rawMax then effMax = rawMax end
    if isFromEvent and rawMax > effMax + 1.0 then
        if scrollOff > effMax + 1.0 and state then
            state._posUsesRawMax = true
        end
        if state and state._posUsesRawMax then
            return rawMax
        end
    end
    return effMax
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
        local isFromEvent = (scrollOff ~= nil)
        if scrollOff == nil then
            scrollOff = ScrollWindowGetOffset(gridViewName) or 0
        end
        if scrollOff < 0 then scrollOff = 0 end
        local rawMaxBot = VerticalScrollbarGetMaxScrollPosition(sbName) or 0
        local maxBotOff = ResolveScrollDenom(scrollOff, isFromEvent, rawMaxBot, state)

        local prevOff = state.lastBotOff or 0
        local prevRow = state.botStartRow or 0
        local botStartRow = reqBotRow
        if botStartRow == nil then
            if maxBotOff > 0 and maxBotScrollRows > 0 then
                if (not isFromEvent) and state._hasBotOff and math.abs(scrollOff - prevOff) < 2.0 then
                    botStartRow = prevRow
                else
                    botStartRow = CalcScrollStartRow(scrollOff, maxBotOff, maxBotScrollRows)
                end
            else
                botStartRow = 0
            end
        end
        if botStartRow < 0 then botStartRow = 0 end
        if botStartRow > maxBotScrollRows then botStartRow = maxBotScrollRows end
        state.botStartRow = botStartRow
        state.lastBotOff  = scrollOff
        state._hasBotOff  = true
        if (not state.inSetup) and (botStartRow ~= prevRow or state._savedBotRow ~= botStartRow) then
            state._savedBotRow = botStartRow
            Artemis.DataStore.SaveNumber("ScrollGridBotRow" .. id, botStartRow)
        end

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
                local divBaseA = ContainerWindow.GetBgOpacity and ContainerWindow.GetBgOpacity() or 0.72
                WindowSetTintColor(dividerName .. "Bg", 12, 15, 22)
                WindowSetAlpha(dividerName .. "Bg", math.min(0.95, divBaseA + 0.14))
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

        -- 4. Anchor right-side vertical scrollbar exclusively to the Lower Scrollable Pane (only when changed)
        if DoesWindowNameExist(sbName) then
            local topOffsetForBot = topRows * 44
            if state._sbTopOffset ~= topOffsetForBot then
                state._sbTopOffset = topOffsetForBot
                WindowClearAnchors(sbName)
                WindowAddAnchor(sbName, "topright", gridViewName, "topright", 0, topOffsetForBot)
                WindowAddAnchor(sbName, "bottomright", gridViewName, "bottomright", 0, 0)
            end
            local wantShowSb = (maxBotScrollRows > 0)
            if state._sbShowing ~= wantShowSb then
                state._sbShowing = wantShowSb
                WindowSetShowing(sbName, wantShowSb)
            end
        end
        return
    end

    -- Case B: Normal 1-Pane SA_Grid (All non-split containers & Root Backpack when Split is OFF)
    if DoesWindowNameExist(dividerName) then
        WindowSetShowing(dividerName, false)
    end
    local compactMaxSlots = (ContainerWindow.HybridModes and ContainerWindow.HybridModes[id] == "SA_Grid")
        and ContainerWindow.GetCompactSmallLimit and ContainerWindow.GetCompactSmallLimit(id) or nil
    if DoesWindowNameExist(sbName) then
        WindowClearAnchors(sbName)
        WindowAddAnchor(sbName, "topright", gridViewName, "topright", 0, 0)
        WindowAddAnchor(sbName, "bottomright", gridViewName, "bottomright", 0, 0)
        if compactMaxSlots then
            WindowSetShowing(sbName, false)
        end
    end

    local visRows = math.max(1, math.floor((gridH + 8) / 44))
    local totalRows = math.max(1, math.ceil(numSockets / cols))
    local maxScrollRows = math.max(0, totalRows - visRows)

    local scrollOff = tonumber(scrollPos)
    local isFromEvent = (scrollOff ~= nil)
    if scrollOff == nil then
        scrollOff = ScrollWindowGetOffset(gridViewName) or 0
    end
    if scrollOff < 0 then scrollOff = 0 end
    local rawMax = VerticalScrollbarGetMaxScrollPosition(sbName) or 0

    ContainerWindow.NormalGridState[id] = ContainerWindow.NormalGridState[id] or { startRow = 0, lastOff = 0 }
    local nState = ContainerWindow.NormalGridState[id]
    local maxOff = ResolveScrollDenom(scrollOff, isFromEvent, rawMax, nState)

    local prevOff = nState.lastOff or 0
    local prevRow = nState.startRow or 0
    local startRow = reqBotRow
    if startRow == nil then
        if maxScrollRows > 0 and maxOff > 0 then
            if (not isFromEvent) and nState._hasOff and math.abs(scrollOff - prevOff) < 2.0 then
                startRow = prevRow
            else
                startRow = CalcScrollStartRow(scrollOff, maxOff, maxScrollRows)
            end
        else
            startRow = 0
        end
    end
    if startRow < 0 then startRow = 0 end
    if startRow > maxScrollRows then startRow = maxScrollRows end
    nState.startRow = startRow
    nState.lastOff  = scrollOff
    nState._hasOff  = true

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
function ContainerWindow.UpdateListItemSlots(id, scrollPos, reqRow)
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
    local isFromEvent = (scrollOff ~= nil)
    if scrollOff == nil then
        scrollOff = ScrollWindowGetOffset(listViewName) or 0
    end
    if scrollOff < 0 then scrollOff = 0 end
    local rawMax = VerticalScrollbarGetMaxScrollPosition(sbName) or 0

    ContainerWindow.ListScrollState[id] = ContainerWindow.ListScrollState[id] or { startRow = 0, lastOff = 0 }
    local lState = ContainerWindow.ListScrollState[id]
    local maxOff = ResolveScrollDenom(scrollOff, isFromEvent, rawMax, lState)

    local prevOff = lState.lastOff or 0
    local prevRow = lState.startRow or 0
    local startRow = reqRow
    if startRow == nil then
        if maxScrollRows > 0 and maxOff > 0 then
            if (not isFromEvent) and lState._hasOff and math.abs(scrollOff - prevOff) < 2.0 then
                startRow = prevRow
            else
                startRow = CalcScrollStartRow(scrollOff, maxOff, maxScrollRows)
            end
        else
            startRow = 0
        end
    end
    if startRow < 0 then startRow = 0 end
    if startRow > maxScrollRows then startRow = maxScrollRows end
    lState.startRow = startRow
    lState.lastOff  = scrollOff
    lState._hasOff  = true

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

-- [BUG-464] Resync scroll rect & effectiveMaxOff after scale/layout changes without triggering Scrolling()
function ContainerWindow.ResyncScrollRect(id)
    if not id or id == 0 then return end
    local this = "ContainerWindow_" .. id
    if not DoesWindowNameExist(this) then return end

    ContainerWindow._ScrollSyncInSetup = ContainerWindow._ScrollSyncInSetup or {}
    if ContainerWindow._ScrollSyncInSetup[id] then return end
    ContainerWindow._ScrollSyncInSetup[id] = true

    local gridViewName = this .. "GridView"
    local listViewName = this .. "ListView"
    local info = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    local data = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id]

    if DoesWindowNameExist(gridViewName) and WindowGetShowing(gridViewName) then
        local sbName = gridViewName .. "Scrollbar"
        ScrollWindowUpdateScrollRect(gridViewName)
        if ContainerWindow.IsSplitActive(id) and ContainerWindow.SplitState[id] then
            local state = ContainerWindow.SplitState[id]
            local prevInSetup = state.inSetup
            state.inSetup = true
            local effMax, rawMax = ProbeEffectiveMaxOff(gridViewName, sbName, 0)
            state.effectiveMaxOff = effMax
            state.rawMaxOff       = rawMax
            state._posUsesRawMax  = false
            local maxR = state.maxBotScrollRows or 0
            local savedRow = tonumber(state.botStartRow) or 0
            if savedRow < 0 then savedRow = 0 end
            if savedRow > maxR then savedRow = maxR end
            local targetOff = (maxR > 0 and effMax > 0) and (savedRow * (effMax / maxR)) or 0
            ScrollWindowSetOffset(gridViewName, targetOff)
            state.lastBotOff = targetOff
            state._hasBotOff = true
            ContainerWindow.UpdateGridItemSlots(id, targetOff, savedRow)
            state.inSetup = prevInSetup
        else
            ContainerWindow.NormalGridState[id] = ContainerWindow.NormalGridState[id] or { startRow = 0, lastOff = 0 }
            local nState = ContainerWindow.NormalGridState[id]
            local effMax, rawMax = ProbeEffectiveMaxOff(gridViewName, sbName, 0)
            nState.effectiveMaxOff = effMax
            nState.rawMaxOff       = rawMax
            nState._posUsesRawMax  = false
            local numSockets = (data and data.numGridSockets) or (info and info.numGridSockets) or 125
            local cols = (info and info.slotsWide and info.slotsWide > 0) and info.slotsWide or 5
            local gridH = (info and info.gridHeight and info.gridHeight > 0) and info.gridHeight or 280
            local visRows = math.max(1, math.floor((gridH + 8) / 44))
            local totalRows = math.max(1, math.ceil(numSockets / cols))
            local maxR = math.max(0, totalRows - visRows)
            local savedRow = tonumber(nState.startRow) or 0
            if savedRow < 0 then savedRow = 0 end
            if savedRow > maxR then savedRow = maxR end
            local targetOff = (maxR > 0 and effMax > 0) and (savedRow * (effMax / maxR)) or 0
            ScrollWindowSetOffset(gridViewName, targetOff)
            nState.lastOff = targetOff
            nState._hasOff = true
            ContainerWindow.UpdateGridItemSlots(id, targetOff, savedRow)
        end
    elseif DoesWindowNameExist(listViewName) and WindowGetShowing(listViewName) then
        local sbName = listViewName .. "Scrollbar"
        ScrollWindowUpdateScrollRect(listViewName)
        ContainerWindow.ListScrollState[id] = ContainerWindow.ListScrollState[id] or { startRow = 0, lastOff = 0 }
        local lState = ContainerWindow.ListScrollState[id]
        local effMax, rawMax = ProbeEffectiveMaxOff(listViewName, sbName, 0)
        lState.effectiveMaxOff = effMax
        lState.rawMaxOff       = rawMax
        lState._posUsesRawMax  = false
        local numItems = (data and data.numItems) or 0
        local listH = (info and info.listHeight and info.listHeight > 0) and info.listHeight or 288
        local visRows = math.max(1, math.floor((listH + 8) / 48))
        local maxR = math.max(0, numItems - visRows)
        local savedRow = tonumber(lState.startRow) or 0
        if savedRow < 0 then savedRow = 0 end
        if savedRow > maxR then savedRow = maxR end
        local targetOff = (maxR > 0 and effMax > 0) and (savedRow * (effMax / maxR)) or 0
        ScrollWindowSetOffset(listViewName, targetOff)
        lState.lastOff = targetOff
        lState._hasOff = true
        ContainerWindow.UpdateListItemSlots(id, targetOff, savedRow)
    end

    ContainerWindow._ScrollSyncInSetup[id] = nil
end

function ContainerWindow.UpdateGridViewSockets(id, cols, gridW, gridH, isTransparent2D)
    local windowName = "ContainerWindow_" .. id
    if not DoesWindowNameExist(windowName) then return end

    local gridViewName = windowName .. "GridView"
    local scrollChild  = gridViewName .. "ScrollChild"
    local sizerName    = scrollChild .. "SplitSizer"
    local sbName       = gridViewName .. "Scrollbar"

    local data = WindowData.ContainerWindow[id]
    local compactMax = (not isTransparent2D)
        and (ContainerWindow.HybridModes and ContainerWindow.HybridModes[id] == "SA_Grid")
        and ContainerWindow.GetCompactSmallLimit and ContainerWindow.GetCompactSmallLimit(id) or nil

    local rows, numSockets
    if compactMax then
        -- BUG-234: Strict N-socket creation only (1..12); never generate 125 sockets for small containers!
        cols       = compactMax
        rows       = 1
        numSockets = compactMax
    else
        cols = math.max(1, cols or 5)
        local maxSlots = math.min((data and data.maxSlots and data.maxSlots > 0) and data.maxSlots or 125, ContainerWindow.MAX_INVENTORY_SLOTS)
        rows = math.ceil(maxSlots / cols)
        numSockets = cols * rows
        if numSockets > ContainerWindow.MAX_INVENTORY_SLOTS then
            numSockets = ContainerWindow.MAX_INVENTORY_SLOTS
        end
        rows = math.ceil(numSockets / cols)
    end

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
        local effMax, rawMax = ProbeEffectiveMaxOff(gridViewName, sbName, 0)
        ContainerWindow.SplitState[id].effectiveMaxOff = effMax
        ContainerWindow.SplitState[id].rawMaxOff       = rawMax
        ContainerWindow.SplitState[id]._posUsesRawMax  = false
        ContainerWindow.SplitState[id]._savedBotRow    = savedBotRow
        local targetOff = (maxBotScrollRows > 0 and effMax > 0) and (savedBotRow * (effMax / maxBotScrollRows)) or 0
        ScrollWindowSetOffset(gridViewName, targetOff)
        ContainerWindow.SplitState[id].lastBotOff = targetOff
        ContainerWindow.SplitState[id]._hasBotOff = true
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

        ContainerWindow._ScrollSyncInSetup = ContainerWindow._ScrollSyncInSetup or {}
        ContainerWindow._ScrollSyncInSetup[id] = true
        ScrollWindowUpdateScrollRect(gridViewName)
        ContainerWindow.NormalGridState[id] = ContainerWindow.NormalGridState[id] or { startRow = 0, lastOff = 0 }
        local nState = ContainerWindow.NormalGridState[id]
        local effMax, rawMax = ProbeEffectiveMaxOff(gridViewName, sbName)
        nState.effectiveMaxOff = effMax
        nState.rawMaxOff       = rawMax
        nState._posUsesRawMax  = false
        if compactMax and DoesWindowNameExist(sbName) then
            WindowSetShowing(sbName, false)
        end
        ContainerWindow.UpdateGridItemSlots(id)
        ContainerWindow._ScrollSyncInSetup[id] = nil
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
    -- BUG-235: Skip heavy grid rendering for silent sub-bag scan containers; keep invisible & mark contents arrived
    if info and info.isSilentScan then
        WindowSetShowing(this, false)
        info.dirty = 0
        if ContainerWindow.SilentScanIds and ContainerWindow.SilentScanIds[id] then
            ContainerWindow.SilentScanIds[id].contentsArrivedAt = (Interface and Interface.TimeSinceLogin) or 0
        end
        return
    end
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

    ContainerWindow.ReleaseRegisteredObjects(id, false)
    ContainerWindow.RegisteredItems[id] = {}

    -- Track Known vs. Newly Acquired Items for [4] NEW Item Highlight (BUG-305: auto-suppress >=5 bulk / 2.0s burst)
    ContainerWindow.KnownItems      = ContainerWindow.KnownItems      or {}
    ContainerWindow.NewItems        = ContainerWindow.NewItems        or {}
    ContainerWindow.RecentNewBurst  = ContainerWindow.RecentNewBurst  or {}
    ContainerWindow.ItemLocationMap = ContainerWindow.ItemLocationMap or {}
    local isFirstSeed = (ContainerWindow.KnownItems[id] == nil)
    if isFirstSeed then
        ContainerWindow.KnownItems[id] = {}
    end
    local now = (Interface and Interface.TimeSinceLogin) or 0
    local isRecentSplit = (DragWindow and (DragWindow.PendingSplitInfo ~= nil or DragWindow.SplitDragSource ~= nil or (DragWindow.LastSplitTimestamp and (now - DragWindow.LastSplitTimestamp) < 1.5))) == true
    local isWithinInitialOpenWindow = isFirstSeed or (forceUpdate == true) or isRecentSplit or ((now - ((info and info.openTime) or 0)) < 0.75)

    local batchNewIds = nil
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
                    if not batchNewIds then batchNewIds = {} end
                    batchNewIds[#batchNewIds + 1] = oid
                end
            end
        end
    end

    local isBulkBurst = false
    if batchNewIds and #batchNewIds > 0 then
        local burst = ContainerWindow.RecentNewBurst[id]
        if not burst then
            burst = { entries = {}, suppressUntil = 0 }
            ContainerWindow.RecentNewBurst[id] = burst
        end
        local entries = burst.entries
        local writeIdx = 1
        for k = 1, #entries do
            local e = entries[k]
            if e and (now - (e.at or 0)) <= 2.0 then
                entries[writeIdx] = e
                writeIdx = writeIdx + 1
            end
        end
        for k = writeIdx, #entries do
            entries[k] = nil
        end
        for k = 1, #batchNewIds do
            entries[#entries + 1] = { id = batchNewIds[k], at = now }
        end

        if #batchNewIds >= 5 or #entries >= 5 or now < (burst.suppressUntil or 0) then
            isBulkBurst = true
            for k = 1, #entries do
                local prevOid = entries[k] and entries[k].id
                if prevOid then
                    ContainerWindow.NewItems[prevOid] = nil
                end
            end
            burst.suppressUntil = now + 2.5
        else
            for k = 1, #batchNewIds do
                ContainerWindow.NewItems[batchNewIds[k]] = true
            end
        end
    end

    -- [BUG-492 / BUG-601] Rare Item Discovery Alert classification (Case 1: New Dropped Bag / Case 2: Backpack Direct Drop / Case 3: World Chest / Ignored: Bank, Secure, Vendor)
    local rda = Artemis and Artemis.RareDropAlert
    if rda then
        local rdaIsRootBp = ContainerWindow.IsPlayerPrimaryBackpack(id)
        if rdaIsRootBp then
            if isFirstSeed or isWithinInitialOpenWindow or isBulkBurst then
                pcall(rda.SeedOwnedItems, contents, numItems)
            elseif batchNewIds and #batchNewIds > 0 then
                pcall(rda.OnBackpackNewItems, id, batchNewIds)
            end
        else
            local rdaIsBank = ContainerWindow.IsPlayerBankContainer(id) or ContainerWindow.IsInPlayerBankHierarchy(id)
            local rdaIsCorpse = ((data and data.isCorpse == true) or (info and info.isCorpse == true))
            local rdaIsVendor = (not rdaIsBank) and (not rdaIsCorpse)
                and (ContainerWindow.IsVendorOrMobileContainer and ContainerWindow.IsVendorOrMobileContainer(id, data) == true)
            local rdaIsSubBag = (not rdaIsBank) and (not rdaIsCorpse) and (not rdaIsVendor)
                and ((ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(id) == true)
                    or (DoesPlayerHaveItem and DoesPlayerHaveItem(id) == true))
            if rdaIsBank or rdaIsVendor then
                pcall(rda.MarkIgnoredContainerItems, id, contents, numItems)
                if rdaIsVendor then
                    pcall(rda.NotifyTradeOrShopActivity, "vendor", 3.0)
                end
            elseif rdaIsSubBag then
                if rda.IsNewDroppedBag and rda.IsNewDroppedBag(id) then
                    pcall(rda.OnNewDroppedBagOpened, id, contents, numItems)
                end
            elseif rdaIsCorpse then
                pcall(rda.OnWorldLootContainerItems, id, contents, numItems)
            elseif ContainerWindow.IsContainerSecuredOrProtected then
                local rdaProt, rdaHasOpl, rdaDragNest = ContainerWindow.IsContainerSecuredOrProtected(id)
                if rdaProt then
                    pcall(rda.MarkIgnoredContainerItems, id, contents, numItems)
                elseif rdaDragNest or rdaHasOpl then
                    pcall(rda.OnWorldLootContainerItems, id, contents, numItems)
                elseif ContainerWindow.WatchContainerProtOpl then
                    ContainerWindow.WatchContainerProtOpl(id)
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

        -- BUG-234: Respect small-capacity compactMax limit (never bloat back to 125 slots; auto-expand if numItems grows!)
        local compactMax = (hybridMode == "SA_Grid") and ContainerWindow.GetCompactSmallLimit and ContainerWindow.GetCompactSmallLimit(id) or nil
        if hybridMode == "SA_Grid" and info and info.compactMax ~= compactMax then
            info.inUpdate = false
            ContainerWindow.ApplyLayoutForMode(id)
            info.inUpdate = true
            compactMax = info.compactMax
        end

        -- Determine highest gridIndex needed so lower-row items are never clamped into Row 1
        local highestNeededSlot
        if compactMax then
            highestNeededSlot = math.max(compactMax, numItems)
            if data then
                data.maxSlots = highestNeededSlot
            end
        else
            highestNeededSlot = (data and data.maxSlots and data.maxSlots > 0) and data.maxSlots or 125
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
        end

        if engineMode == "Grid" and (not data.numGridSockets or data.numGridSockets < highestNeededSlot) then
            local cols  = (info and info.slotsWide) or (compactMax or 5)
            local gridH = (info and info.gridHeight) or (compactMax and 44 or 220)
            local reqGridW = compactMax and (cols * 44) or (cols * 44 + 16)
            ContainerWindow.UpdateGridViewSockets(id, cols, reqGridW, gridH, hybridMode == "2D_Grid")
        end

        -- Multi-pass grid slot assignment so items with invalid/duplicate gridIndex never steal occupied slots
        -- or shift existing rows upward
        local usedGridSlots = {}
        local assignedSlots = {}
        local maxGridSlots  = compactMax
            and math.max(compactMax, numItems)
            or  math.max((data and data.numGridSockets) or 125, highestNeededSlot)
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
        ContainerWindow.GridToSlotMap = ContainerWindow.GridToSlotMap or {}
        local g2sMap = {}
        ContainerWindow.GridToSlotMap[id] = g2sMap
        local hasUnresolvedItem = false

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
                g2sMap[gIdx]   = i

                ContainerWindow.ItemLocationMap[oid] = {
                    containerId = id,
                    gridIndex   = gIdx,
                    slotNum     = i,
                }

                ContainerWindow.RegisteredItems[id][oid] = true
                local objInf = ContainerWindow.EnsureObjectInfo(oid, false, true)
                if not objInf or (tonumber(objInf.objectType) or 0) <= 0 then
                    hasUnresolvedItem = true
                end
                ContainerWindow.UpdateObject(this, oid, i)
            end
        end
        if info then
            info.needsFollowUp = hasUnresolvedItem or (numItems == 0)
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

    -- BUG-398: Keep KnownBackpackDirectChildren & tier-2 sub-bag snapshot/changeSeq synced on live content updates
    if ContainerWindow.SnapshotPlayerSubBagItems then
        ContainerWindow.SnapshotPlayerSubBagItems(id, false)
    end

    -- [BUG-629] Persist confirmed container identity & live count into SubContCountCache so parent slot count survives closing
    do
        local selfObj   = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
        local selfProps = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[id]
        local isSpecialSelf = (ItemProperties and ItemProperties.IsQuiverItem and ItemProperties.IsQuiverItem(selfObj, selfProps))
            or (ItemProperties and ItemProperties.IsFirstAidBeltItem and ItemProperties.IsFirstAidBeltItem(selfObj, selfProps))
        local liveCacheCnt = numItems
        if isSpecialSelf and ItemProperties and ItemProperties.SumLiveOrSnapshotContainerQuantity then
            local sSum = ItemProperties.SumLiveOrSnapshotContainerQuantity(id, true)
            if sSum ~= nil then liveCacheCnt = sSum end
        elseif selfProps and ExtractContainerCountsFromOPL then
            local oplCur = ExtractContainerCountsFromOPL(selfProps)
            if oplCur ~= nil and oplCur >= numItems then
                liveCacheCnt = oplCur
            end
        end
        ContainerWindow.MarkConfirmedSubContainer(id)
        ContainerWindow.SetSubContCountCacheEntry(id, {
            count = liveCacheCnt,
            text  = nil,
            kind  = isSpecialSelf and "special" or "container",
            at    = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
        })
    end

    -- If this container is itself a sub-container inside another open container (e.g. backpack / house secure),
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
    else
        ContainerWindow.UpdateContainerTitle(id)
        ContainerWindow.UpdateContainerHeaderIcon(id)
        ContainerWindow.UpdateBackpackWeightDisplay(id)
    end
    ContainerWindow.CheckPlayerCorpseRecovered(id, false)
end

local function IsSubContainerOrQuiverCandidate(item, objectId)
    local oid = tonumber(objectId or (item and item.objectId)) or 0
    if oid > 0 and ContainerWindow.ConfirmedSubContainers and ContainerWindow.ConfirmedSubContainers[oid] then
        return true
    end
    if not item and oid > 0 and WindowData and WindowData.ObjectInfo then
        item = WindowData.ObjectInfo[oid]
    end
    if item then
        local ot = tonumber(item.objectType) or 0
        if ot > 0 and EnsureKnownContainerObjTypes()[ot] then
            return true
        end
        if ContainerWindow.ClassifyItemVisualCategory and ContainerWindow.ClassifyItemVisualCategory(item, oid) == "container" then
            return true
        end
        local nameW = item.name
        if nameW and nameW ~= L"" then
            local s = (type(nameW) == "string") and nameW
                or (Artemis and Artemis.S and Artemis.S(nameW))
                or (WStringToString and WStringToString(nameW))
                or ""
            if s ~= "" then
                local low = string.lower(s)
                if string.find(s, "矢筒", 1, true) -- loc-skip:opl-match
                    or string.find(low, "quiver", 1, true)
                    or string.find(s, "応急処置", 1, true) -- loc-skip:opl-match
                    or string.find(low, "first aid", 1, true)
                    or string.find(s, "ベルト", 1, true) -- loc-skip:opl-match
                    or string.find(low, "belt", 1, true)
                    or string.find(s, "ボックス", 1, true) -- loc-skip:opl-match
                    or string.find(s, "箱", 1, true) -- loc-skip:opl-match
                    or string.find(s, "バッグ", 1, true) -- loc-skip:opl-match
                    or string.find(s, "袋", 1, true) -- loc-skip:opl-match
                    or string.find(s, "ポーチ", 1, true) -- loc-skip:opl-match
                    or string.find(s, "サッチェル", 1, true) -- loc-skip:opl-match
                    or string.find(s, "トランク", 1, true) -- loc-skip:opl-match
                    or string.find(s, "かご", 1, true) -- loc-skip:opl-match
                    or string.find(s, "バスケット", 1, true) -- loc-skip:opl-match
                    or string.find(s, "クレート", 1, true) -- loc-skip:opl-match
                    or string.find(s, "樽", 1, true) -- loc-skip:opl-match
                    or string.find(s, "たんす", 1, true) -- loc-skip:opl-match
                    or string.find(s, "キャビネット", 1, true) -- loc-skip:opl-match
                    or string.find(s, "金庫", 1, true) -- loc-skip:opl-match
                    or string.find(low, "box", 1, true)
                    or string.find(low, "bag", 1, true)
                    or string.find(low, "pouch", 1, true)
                    or string.find(low, "chest", 1, true)
                    or string.find(low, "backpack", 1, true)
                    or string.find(low, "satchel", 1, true)
                    or string.find(low, "trunk", 1, true)
                    or string.find(low, "basket", 1, true)
                    or string.find(low, "crate", 1, true)
                    or string.find(low, "keg", 1, true)
                    or string.find(low, "barrel", 1, true)
                    or string.find(low, "cabinet", 1, true)
                    or string.find(low, "strongbox", 1, true)
                then
                    return true
                end
            end
        end
    end
    return false
end

-- Extract the item/ammo/bandage count of a sub-container (bag/pouch/box/chest/quiver/first aid belt).
-- Returns: numericCount (number|nil), optionalDisplayText (string|nil, e.g. "~320" for unloaded First Aid Belt)
function ContainerWindow.GetSubContainerItemCount(objectId, item, containerId, forceRefresh)
    if not objectId or objectId == 0 then
        return nil, nil
    end

    if not item and WindowData and WindowData.ObjectInfo then
        item = WindowData.ObjectInfo[objectId]
    end
    local existingProps = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objectId])
        or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[objectId] and ItemProperties.CachedObjectProps[objectId].data)
        or nil
    local isQuiverOrBelt = (ItemProperties and ItemProperties.IsQuiverItem and ItemProperties.IsQuiverItem(item, existingProps))
        or (ItemProperties and ItemProperties.IsFirstAidBeltItem and ItemProperties.IsFirstAidBeltItem(item, existingProps))

    -- 1. If the sub-container is currently open:
    --    For Quiver / First Aid Belt return total stack quantity sum (not stack count 1); for regular bags return OPL/numItems.
    if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId]
        and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
        and WindowData.ContainerWindow[objectId].numItems ~= nil then
        if isQuiverOrBelt and ItemProperties and ItemProperties.SumLiveOrSnapshotContainerQuantity then
            local liveSum = ItemProperties.SumLiveOrSnapshotContainerQuantity(objectId, true)
            if liveSum ~= nil then
                ContainerWindow.MarkConfirmedSubContainer(objectId)
                ContainerWindow.SetSubContCountCacheEntry(objectId, { count = liveSum, text = nil, kind = "special" })
                return liveSum, nil
            end
        end
        local openNum = tonumber(WindowData.ContainerWindow[objectId].numItems)
        if existingProps and ExtractContainerCountsFromOPL then
            local oplCur = ExtractContainerCountsFromOPL(existingProps)
            if oplCur ~= nil and (openNum == nil or oplCur >= openNum) then
                openNum = oplCur
            end
        end
        if openNum ~= nil then
            ContainerWindow.MarkConfirmedSubContainer(objectId)
            ContainerWindow.SetSubContCountCacheEntry(objectId, { count = openNum, text = nil, kind = "container" })
        end
        return openNum, nil
    end

    -- 1b. [BUG-562] For loaded First Aid Belt snapshot (after login scan or open), return exact bandage count with 0 extra OPL!
    if ItemProperties and ItemProperties.IsFirstAidBeltItem and ItemProperties.IsFirstAidBeltItem(item, existingProps)
        and ItemProperties.SumLiveOrSnapshotContainerQuantity
    then
        local snapSum = ItemProperties.SumLiveOrSnapshotContainerQuantity(objectId, false)
        if snapSum ~= nil then
            ContainerWindow.MarkConfirmedSubContainer(objectId)
            ContainerWindow.SetSubContCountCacheEntry(objectId, { count = snapSum, text = nil, kind = "first_aid_belt" })
            return snapSum, nil
        end
    end

    -- 1c. [BUG-629] Fast-path scalar SubContCountCache (0 packets, 0 ItemProperties registrations, survives sub-bag close/redraw)
    if forceRefresh then
        ContainerWindow.SetSubContCountCacheEntry(objectId, nil)
    elseif ContainerWindow.SubContCountCache and ContainerWindow.SubContCountCache[objectId] then
        local cachedSub = ContainerWindow.SubContCountCache[objectId]
        if cachedSub.count ~= nil then
            return cachedSub.count, cachedSub.text
        end
    end

    -- 2. Inspect ItemProperties via shared ItemProperties.ResolveSpecialContainerCount (Quiver / First Aid Belt / Container)
    -- [BUG-404] Passive read if already registered; only issue new RegisterWindowData for sub-container/quiver/belt candidates!
    if WindowData and WindowData.ItemProperties then
        local isSubCand   = IsSubContainerOrQuiverCandidate(item, objectId)
        local isHovered   = (WindowData.ItemProperties.CurrentHover == objectId)
        local hasExisting = (WindowData.ItemProperties[objectId] ~= nil)
        if not hasExisting and not isSubCand then
            if WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
                and WindowData.ContainerWindow[objectId].numItems ~= nil then
                return tonumber(WindowData.ContainerWindow[objectId].numItems), nil
            end
            return nil, nil
        end
        if forceRefresh and isSubCand and not isHovered and hasExisting then
            SafeReleaseSubContProp(objectId)
        end
        local wasRegistered = (WindowData.ItemProperties[objectId] ~= nil)
        if not wasRegistered and isSubCand and RegisterWindowData then
            pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
        end

        local data = WindowData.ItemProperties[objectId]
        local hasAnyProps = (data ~= nil) and ((data.PropertiesTids and #data.PropertiesTids > 0) or (data.PropertiesList and #data.PropertiesList > 0))
        if hasAnyProps then
            local spCnt, spText, spKind = nil, nil, nil
            if ItemProperties and ItemProperties.ResolveSpecialContainerCount then
                spCnt, spText, spKind = ItemProperties.ResolveSpecialContainerCount(objectId, data, item)
            end
            local isComplete = IsCompleteSubContProps(data)

            if spCnt ~= nil then
                ContainerWindow.MarkConfirmedSubContainer(objectId)
                ContainerWindow.SetSubContCountCacheEntry(objectId, {
                    count = spCnt,
                    text  = spText,
                    kind  = spKind or "container",
                    at    = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
                })
                if not wasRegistered then
                    SafeReleaseSubContProp(objectId)
                end
                if ContainerWindow.PendingSubContProps then
                    ContainerWindow.PendingSubContProps[objectId] = nil
                end
                return spCnt, spText
            end

            -- [BUG-629] Guard against 1-line name-only stub OPL (#PropertiesTids < 2 and #PropertiesList < 2):
            -- Do NOT prematurely UnregisterWindowData or drop polling; keep waiting until real multi-line OPL arrives!
            if isSubCand and not isComplete then
                if containerId and containerId ~= 0 then
                    ContainerWindow.PendingSubContProps = ContainerWindow.PendingSubContProps or {}
                    if not ContainerWindow.PendingSubContProps[objectId] then
                        ContainerWindow.PendingSubContProps[objectId] = {
                            containerId    = containerId,
                            attempts       = 0,
                            registeredByUs = (not wasRegistered),
                            nextCheckAt    = ((Interface and Interface.TimeSinceLogin) or 0) + 0.08,
                        }
                    elseif not wasRegistered then
                        ContainerWindow.PendingSubContProps[objectId].registeredByUs = true
                    end
                elseif not wasRegistered then
                    SafeReleaseSubContProp(objectId)
                end
                return nil, nil
            end

            -- Genuine complete OPL (2+ lines) with no container count -> release safely and harvest charges if present
            if not wasRegistered then
                SafeReleaseSubContProp(objectId)
            end
            if ContainerWindow.PendingSubContProps then
                ContainerWindow.PendingSubContProps[objectId] = nil
            end
            if spKind == "first_aid_belt" then
                return nil, nil
            end
            -- [BUG-387 / BUG-404] Harvest charges/SoT from already-loaded OPL data with 0 extra packets before returning
            if ItemProperties and ItemProperties.ParseHotbarDisplayInfoFromProps then
                local chInfo = ItemProperties.ParseHotbarDisplayInfoFromProps(objectId, data, item)
                if chInfo and chInfo.ready then
                    ContainerWindow.SetChargeCacheEntry(objectId, {
                        charges             = (chInfo.charges ~= nil) and chInfo.charges or false,
                        chargeTid           = chInfo.chargeTid,
                        transcendencePoints = (chInfo.transcendencePoints ~= nil) and chInfo.transcendencePoints or false,
                        at                  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
                    })
                    if (DoesPlayerHaveItem and DoesPlayerHaveItem(objectId) == true)
                        and ItemProperties._HotbarDisplayInfoCache
                    then
                        ItemProperties._HotbarDisplayInfoCache[objectId] = {
                            propsRef = data,
                            info     = chInfo,
                        }
                    end
                end
            end
        else
            -- PropertiesTids not yet populated by C++ engine; if this is a container item, keep registered and poll on FastTick
            if containerId and containerId ~= 0 and isSubCand then
                ContainerWindow.PendingSubContProps = ContainerWindow.PendingSubContProps or {}
                if not ContainerWindow.PendingSubContProps[objectId] then
                    ContainerWindow.PendingSubContProps[objectId] = {
                        containerId    = containerId,
                        attempts       = 0,
                        registeredByUs = (not wasRegistered),
                        nextCheckAt    = ((Interface and Interface.TimeSinceLogin) or 0) + 0.08,
                    }
                elseif not wasRegistered then
                    ContainerWindow.PendingSubContProps[objectId].registeredByUs = true
                end
            elseif not wasRegistered then
                SafeReleaseSubContProp(objectId)
            end
        end
    end

    -- 3. Fallback to cached WindowData.ContainerWindow[objectId] if previously opened
    if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
        and WindowData.ContainerWindow[objectId].numItems ~= nil then
        if isQuiverOrBelt and ItemProperties and ItemProperties.SumLiveOrSnapshotContainerQuantity then
            local sumVal = ItemProperties.SumLiveOrSnapshotContainerQuantity(objectId, false)
            if sumVal ~= nil then
                return sumVal, nil
            end
            return nil, nil
        end
        return tonumber(WindowData.ContainerWindow[objectId].numItems), nil
    end

    return nil, nil
end

----------------------------------------------------------------
-- BUG-387: Closed Player Sub-Bag Item Snapshot & Paced Async Charge OPL Queue
----------------------------------------------------------------
ContainerWindow.KnownPlayerSubBagItems       = ContainerWindow.KnownPlayerSubBagItems       or {}
ContainerWindow.KnownSubBagItemMeta          = ContainerWindow.KnownSubBagItemMeta          or {}
ContainerWindow.KnownBackpackDirectChildren  = ContainerWindow.KnownBackpackDirectChildren  or {}
ContainerWindow.PlayerSubBagChangeSeq        = ContainerWindow.PlayerSubBagChangeSeq        or 0
ContainerWindow.ChargeCache                  = ContainerWindow.ChargeCache                  or {}
ContainerWindow.ChargeCacheCount             = ContainerWindow.ChargeCacheCount             or 0
ContainerWindow.ProtectCache                 = ContainerWindow.ProtectCache                 or {}
ContainerWindow.ProtectCacheCount            = ContainerWindow.ProtectCacheCount            or 0
ContainerWindow.BookTitleCache               = ContainerWindow.BookTitleCache               or {}
ContainerWindow.BookTitleCacheCount          = ContainerWindow.BookTitleCacheCount          or 0
ContainerWindow.PendingBookTitleReprobes     = ContainerWindow.PendingBookTitleReprobes     or {}
ContainerWindow._ProtectMarkTopRight         = ContainerWindow._ProtectMarkTopRight         or {}
ContainerWindow.ChargeQueueList              = ContainerWindow.ChargeQueueList              or {}
ContainerWindow.ChargeQueueHead              = ContainerWindow.ChargeQueueHead              or 1
ContainerWindow.BookTitlePriorityQueue       = ContainerWindow.BookTitlePriorityQueue       or {}
ContainerWindow.BookTitlePriorityHead        = ContainerWindow.BookTitlePriorityHead        or 1
ContainerWindow._PostLoginBookTitleSwept     = ContainerWindow._PostLoginBookTitleSwept     or false
ContainerWindow.ChargeQueued                 = ContainerWindow.ChargeQueued                 or {}
ContainerWindow.ChargeInFlight               = ContainerWindow.ChargeInFlight               or {}
ContainerWindow.ChargeInFlightCount          = ContainerWindow.ChargeInFlightCount          or 0
ContainerWindow.PendingChargeReprobes        = ContainerWindow.PendingChargeReprobes        or {}
ContainerWindow._HadSilentChargeProbes       = ContainerWindow._HadSilentChargeProbes       or false

local CHARGE_OPL_MAX_INFLIGHT    = 8
local CHARGE_OPL_BUDGET          = 4
local CHARGE_OPL_TIMEOUT_SEC     = 3.0
local CHARGE_OPL_MAX_RETRIES     = 1
local BOOK_TITLE_OPL_MAX_RETRIES = 4
local CHARGE_CACHE_MAX        = 1024
local CHARGE_CACHE_TARGET     = 768
local PROTECT_CACHE_MAX       = 512
local PROTECT_CACHE_TARGET    = 384
local BOOK_TITLE_CACHE_MAX    = 256
local BOOK_TITLE_CACHE_TARGET = 192

-- [BUG-404] Bounded ChargeCache writer with amortized oldest-first eviction for non-owned/closed items (prevents VA growth)
function ContainerWindow.SetChargeCacheEntry(oid, entry)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    ContainerWindow.ChargeCache = ContainerWindow.ChargeCache or {}
    local existed = (ContainerWindow.ChargeCache[oid] ~= nil)
    if entry == nil then
        if existed then
            ContainerWindow.ChargeCache[oid] = nil
            ContainerWindow.ChargeCacheCount = math.max(0, (ContainerWindow.ChargeCacheCount or 1) - 1)
        end
        return
    end
    ContainerWindow.ChargeCache[oid] = entry
    if not existed then
        ContainerWindow.ChargeCacheCount = (ContainerWindow.ChargeCacheCount or 0) + 1
        if ContainerWindow.ChargeCacheCount > CHARGE_CACHE_MAX then
            local evictCandidates = {}
            local openConts = ContainerWindow.OpenContainers or {}
            local locMap    = ContainerWindow.ItemLocationMap or {}
            local totalLive = 0
            for k, v in pairs(ContainerWindow.ChargeCache) do
                totalLive = totalLive + 1
                if k ~= oid then
                    local owned = (DoesPlayerHaveItem and DoesPlayerHaveItem(k) == true)
                    local loc   = locMap[k]
                    local inOpen = (loc and loc.containerId and openConts[loc.containerId] ~= nil) == true
                    if not owned and not inOpen then
                        evictCandidates[#evictCandidates + 1] = { id = k, at = (type(v) == "table" and tonumber(v.at)) or 0 }
                    end
                end
            end
            ContainerWindow.ChargeCacheCount = totalLive
            if totalLive > CHARGE_CACHE_MAX and #evictCandidates > 0 then
                table.sort(evictCandidates, function(a, b) return a.at < b.at end)
                local toDrop = math.min(#evictCandidates, math.max(1, totalLive - CHARGE_CACHE_TARGET))
                for i = 1, toDrop do
                    ContainerWindow.ChargeCache[evictCandidates[i].id] = nil
                    totalLive = totalLive - 1
                end
                ContainerWindow.ChargeCacheCount = totalLive
            end
        end
    end
end

-- [BUG-496] Bounded Insured / Blessed / Cursed cache & Paperdoll-identical OPL parser for Backpack hierarchy
function ContainerWindow.SetProtectCacheEntry(oid, entry)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    ContainerWindow.ProtectCache = ContainerWindow.ProtectCache or {}
    local existed = (ContainerWindow.ProtectCache[oid] ~= nil)
    if entry == nil then
        if existed then
            ContainerWindow.ProtectCache[oid] = nil
            ContainerWindow.ProtectCacheCount = math.max(0, (ContainerWindow.ProtectCacheCount or 1) - 1)
        end
        return
    end
    ContainerWindow.ProtectCache[oid] = entry
    if not existed then
        ContainerWindow.ProtectCacheCount = (ContainerWindow.ProtectCacheCount or 0) + 1
        if ContainerWindow.ProtectCacheCount > PROTECT_CACHE_MAX then
            local evictCandidates = {}
            local fallbackCandidates = {}
            local openConts = ContainerWindow.OpenContainers or {}
            local locMap    = ContainerWindow.ItemLocationMap or {}
            local totalLive = 0
            for k, v in pairs(ContainerWindow.ProtectCache) do
                totalLive = totalLive + 1
                if k ~= oid then
                    local atVal  = (type(v) == "table" and tonumber(v.at)) or 0
                    local owned  = (DoesPlayerHaveItem and DoesPlayerHaveItem(k) == true)
                    local loc    = locMap[k]
                    local inOpen = (loc and loc.containerId and openConts[loc.containerId] ~= nil) == true
                    if not owned and not inOpen then
                        evictCandidates[#evictCandidates + 1] = { id = k, at = atVal }
                    else
                        fallbackCandidates[#fallbackCandidates + 1] = { id = k, at = atVal }
                    end
                end
            end
            ContainerWindow.ProtectCacheCount = totalLive
            if totalLive > PROTECT_CACHE_MAX then
                if #evictCandidates > 0 then
                    table.sort(evictCandidates, function(a, b) return a.at < b.at end)
                    local toDrop = math.min(#evictCandidates, math.max(1, totalLive - PROTECT_CACHE_TARGET))
                    for i = 1, toDrop do
                        ContainerWindow.ProtectCache[evictCandidates[i].id] = nil
                        totalLive = totalLive - 1
                    end
                end
                if totalLive > PROTECT_CACHE_MAX and #fallbackCandidates > 0 then
                    table.sort(fallbackCandidates, function(a, b) return a.at < b.at end)
                    local toDrop = math.min(#fallbackCandidates, math.max(1, totalLive - PROTECT_CACHE_TARGET))
                    for i = 1, toDrop do
                        ContainerWindow.ProtectCache[fallbackCandidates[i].id] = nil
                        totalLive = totalLive - 1
                    end
                end
                ContainerWindow.ProtectCacheCount = totalLive
            end
        end
    end
end

local function ExtractProtectionFlagsFromProps(props)
    if not props then return nil end
    local tids = props.PropertiesTids
    local list = props.PropertiesList
    local hasTids = (type(tids) == "table" and #tids > 0)
    local hasList = (type(list) == "table" and #list > 0)
    if not hasTids and not hasList then
        return nil
    end

    local isInsured = false
    local isBlessed = false
    local isCursed  = false

    -- 1. Primary TID scan (identical to PaperdollManager.ExtractSlotMetadata:
    --    1061682 = Insured, 1038021 / 1075210 = Blessed, 1049643 = Cursed;
    --    TID 1155536 "Shard Bound" is intentionally excluded from isBlessed.)
    if hasTids then
        for i = 1, #tids do
            local tid = tonumber(tids[i]) or 0
            if tid == 1061682 then
                isInsured = true
            elseif tid == 1038021 or tid == 1075210 then
                isBlessed = true
            elseif tid == 1049643 then
                isCursed = true
            end
        end
    end

    -- 2. Fallback PropertiesList text check (line 2+, excludes bracelet / ブレスレット)
    if not isInsured and not isBlessed and hasList and #list >= 2 and wstring and wstring.find and wstring.lower then
        for i = 2, #list do
            local lineW = list[i]
            if lineW then
                local low = wstring.lower(lineW)
                if wstring.find(low, L"insured") or wstring.find(lineW, W("保険")) then
                    isInsured = true
                elseif (wstring.find(low, L"blessed") and not wstring.find(low, L"bracelet"))
                    or (wstring.find(lineW, W("ブレス")) and not wstring.find(lineW, W("ブレスレット")))
                then
                    isBlessed = true
                end
            end
        end
    end

    return {
        isInsured = isInsured,
        isBlessed = isBlessed,
        isCursed  = isCursed,
        at        = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
    }
end

-- BUG-593: Shared public export of BUG-496 Insured / Blessed / Cursed OPL parser
function ContainerWindow.ExtractProtectionFlags(props)
    return ExtractProtectionFlagsFromProps(props)
end

function ContainerWindow.GetItemProtectionMark(oid, item, containerId)
    oid = tonumber(oid) or 0
    containerId = tonumber(containerId) or 0
    if oid <= 0 or containerId <= 0 then return nil end
    if not (ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(containerId)) then
        return nil
    end
    local optInsured = ContainerWindow.GetGridOption("BackpackInsuredMark")
    local optBlessed = ContainerWindow.GetGridOption("BackpackBlessedMark")
    if not optInsured and not optBlessed then
        return nil
    end

    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    local optOverride = nil
    if PaperdollWindow and PaperdollWindow.InsureOptimistic and PaperdollWindow.InsureOptimistic[oid] then
        local opt = PaperdollWindow.InsureOptimistic[oid]
        if now <= (tonumber(opt.expireAt) or 0) then
            optOverride = (opt.isInsured == true)
        end
    end

    local cached = ContainerWindow.ProtectCache and ContainerWindow.ProtectCache[oid]
    if cached then
        if optOverride ~= nil then
            return {
                isInsured = optOverride,
                isBlessed = cached.isBlessed == true,
                isCursed  = cached.isCursed == true,
            }
        end
        return cached
    end

    -- Reuse live WindowData.ItemProperties or Bridge CachedObjectProps (0 extra OPL packets)
    local liveProps = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid])
        or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[oid])
        or nil
    if liveProps then
        local parsed = ExtractProtectionFlagsFromProps(liveProps)
        if parsed then
            ContainerWindow.SetProtectCacheEntry(oid, parsed)
            if optOverride ~= nil then
                return {
                    isInsured = optOverride,
                    isBlessed = parsed.isBlessed == true,
                    isCursed  = parsed.isCursed == true,
                }
            end
            return parsed
        end
    end

    -- Reuse PaperdollWindow.LastValidSlotMeta if recently worn/inspected on PD
    local pdMeta = PaperdollWindow and PaperdollWindow.LastValidSlotMeta and PaperdollWindow.LastValidSlotMeta[oid]
    if pdMeta then
        return {
            isInsured = (optOverride ~= nil) and optOverride or (pdMeta.isInsured == true),
            isBlessed = pdMeta.isBlessed == true,
            isCursed  = pdMeta.isCursed == true,
        }
    end

    -- Queue throttled zero-leak async OPL probe
    if ContainerWindow.EnqueueChargeOpl then
        ContainerWindow.EnqueueChargeOpl(oid, containerId, false, 0, true)
    end
    if optOverride == true then
        return { isInsured = true, isBlessed = false, isCursed = false }
    end
    return nil
end

-- [BUG-555] O(1) Runebook (8901) / Runic Atlas (39958/39959) filter & bounded OPL book-title cache
local BOOK_TITLE_IGNORE_TIDS = {
    [1038021] = true, -- blessed
    [1075210] = true, -- blessed (alt)
    [1061682] = true, -- insured
    [1076228] = true, -- insured (alt)
    [1049643] = true, -- cursed
    [1155536] = true, -- shard bound
    [1072788] = true, -- weight (1 stone)
    [1072789] = true, -- weight (N stones)
    [1061119] = true, -- charges
    [1061120] = true, -- max charges
    [1060636] = true, -- exceptional
    [1050043] = true, -- crafted by
    [1153540] = true, -- rune count / max
    [1156443] = true, -- runic atlas name
    [1070966] = true, -- runic atlas alt
    [1041267] = true, -- runebook name
    [1028901] = true, -- runebook alt
    [1072241] = true, -- contents
    [1073839] = true, -- contents
    [1073840] = true, -- contents
    [1073841] = true, -- contents
    [501643]  = true, -- locked down
    [501644]  = true, -- locked down & secure
    [1061837] = true, -- locked down & secure
    [1061277] = true, -- security level
    [1061278] = true, -- security level
    [1061279] = true, -- security level
    [1061600] = true, -- owner only
    [1061601] = true, -- co-owners
    [1061602] = true, -- friends
}

function ContainerWindow.IsBookTitleTargetItem(item)
    if not item then return false end
    local ot = tonumber(item.objectType) or 0
    return (ot == 8901 or ot == 39958 or ot == 39959)
end

function ContainerWindow.SetBookTitleCacheEntry(oid, entry)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    ContainerWindow.BookTitleCache = ContainerWindow.BookTitleCache or {}
    local existed = (ContainerWindow.BookTitleCache[oid] ~= nil)
    if entry == nil then
        if existed then
            ContainerWindow.BookTitleCache[oid] = nil
            ContainerWindow.BookTitleCacheCount = math.max(0, (ContainerWindow.BookTitleCacheCount or 1) - 1)
        end
        return
    end
    ContainerWindow.BookTitleCache[oid] = entry
    if not existed then
        ContainerWindow.BookTitleCacheCount = (ContainerWindow.BookTitleCacheCount or 0) + 1
        if ContainerWindow.BookTitleCacheCount > BOOK_TITLE_CACHE_MAX then
            local evictCandidates = {}
            local fallbackCandidates = {}
            local openConts = ContainerWindow.OpenContainers or {}
            local locMap    = ContainerWindow.ItemLocationMap or {}
            local totalLive = 0
            for k, v in pairs(ContainerWindow.BookTitleCache) do
                totalLive = totalLive + 1
                if k ~= oid then
                    local atVal  = (type(v) == "table" and tonumber(v.at)) or 0
                    local owned  = (DoesPlayerHaveItem and DoesPlayerHaveItem(k) == true)
                    local loc    = locMap[k]
                    local inOpen = (loc and loc.containerId and openConts[loc.containerId] ~= nil) == true
                    if not owned and not inOpen then
                        evictCandidates[#evictCandidates + 1] = { id = k, at = atVal }
                    else
                        fallbackCandidates[#fallbackCandidates + 1] = { id = k, at = atVal }
                    end
                end
            end
            ContainerWindow.BookTitleCacheCount = totalLive
            if totalLive > BOOK_TITLE_CACHE_MAX then
                if #evictCandidates > 0 then
                    table.sort(evictCandidates, function(a, b) return a.at < b.at end)
                    local toDrop = math.min(#evictCandidates, math.max(1, totalLive - BOOK_TITLE_CACHE_TARGET))
                    for i = 1, toDrop do
                        ContainerWindow.BookTitleCache[evictCandidates[i].id] = nil
                        totalLive = totalLive - 1
                    end
                end
                if totalLive > BOOK_TITLE_CACHE_MAX and #fallbackCandidates > 0 then
                    table.sort(fallbackCandidates, function(a, b) return a.at < b.at end)
                    local toDrop = math.min(#fallbackCandidates, math.max(1, totalLive - BOOK_TITLE_CACHE_TARGET))
                    for i = 1, toDrop do
                        ContainerWindow.BookTitleCache[fallbackCandidates[i].id] = nil
                        totalLive = totalLive - 1
                    end
                end
                ContainerWindow.BookTitleCacheCount = totalLive
            end
        end
    end
end

local function TrimBookTitleUtf8(s)
    if type(s) ~= "string" then return "" end
    s = s:gsub("<[^>]+>", "")
    s = s:gsub("[\r\n\t]+", " ")
    while true do
        local prev = s
        s = s:gsub("^%s+", ""):gsub("%s+$", "")
        s = s:gsub("^\227\128\128+", ""):gsub("\227\128\128+$", "")
        if s == prev then break end
    end
    return s
end

local function IsBoilerplateBookOplLine(s)
    if not s or s == "" then return true end
    local low = string.lower(s)
    if s == "ルーンブック" or s == "ルニックアトラス"
        or low == "runebook" or low == "a runebook"
        or low == "runic atlas" or low == "a runic atlas"
        or low == "blessed" or low == "insured" or low == "cursed"
        or low == "exceptional" or low == "shard bound"
    then
        return true
    end
    if string.find(s, "^ブレス") or string.find(s, "^祝福")
        or string.find(s, "^保険") or string.find(s, "^呪い")
        or string.find(s, "^シャード帰属") or string.find(s, "^高品質")
        or string.find(s, "^重量") or string.find(low, "^weight")
        or string.find(s, "^製作者") or string.find(s, "^作成者")
        or string.find(low, "^crafted by")
        or string.find(s, "チャージ", 1, true) or string.find(low, "charge", 1, true)
        or string.find(s, "^中身") or string.find(low, "^contents")
        or string.find(s, "ロックダウン", 1, true) or string.find(low, "locked down", 1, true)
        or string.find(s, "セキュア", 1, true) or string.find(low, "secure", 1, true)
        or string.find(s, "セキュリティ", 1, true) or string.find(low, "security", 1, true)
        or string.find(s, "アクセスレベル", 1, true) or string.find(low, "access level", 1, true)
        or string.find(s, "^%d+%s*/%s*%d+$")
        or string.find(low, "^runes?%s*[:：]%s*%d+")
        or string.find(s, "^ルーン%s*[:：]%s*%d+")
    then
        return true
    end
    return false
end

local BOOK_TITLE_MAX_UNITS = 6 -- [BUG-556] 6 half-width units (up to 6 ASCII or 3 full-width JP chars)

-- [BUG-556] UTF-8 character-boundary truncation by half-width (1) / full-width (2) units (no ellipsis)
function ContainerWindow.TruncateBookTitleForSlot(utf8Str, maxUnits)
    if type(utf8Str) ~= "string" or utf8Str == "" then
        return ""
    end
    local limit = tonumber(maxUnits) or BOOK_TITLE_MAX_UNITS
    if limit <= 0 then
        return ""
    end
    local len = #utf8Str
    local pos = 1
    local units = 0
    local endPos = 0
    while pos <= len do
        local b1 = string.byte(utf8Str, pos)
        if not b1 then break end
        local charLen = 1
        local charUnits = 1
        if b1 < 0x80 then
            charLen = 1
            charUnits = 1
        elseif b1 >= 0xC0 and b1 < 0xE0 then
            charLen = 2
            charUnits = 2
        elseif b1 >= 0xE0 and b1 < 0xF0 then
            charLen = 3
            -- Half-width Katakana U+FF61..U+FF9F (EF BD A1 .. EF BE 9F) count as 1 unit
            local b2 = string.byte(utf8Str, pos + 1) or 0
            local b3 = string.byte(utf8Str, pos + 2) or 0
            if b1 == 0xEF and ((b2 == 0xBD and b3 >= 0xA1) or (b2 == 0xBE and b3 <= 0x9F)) then
                charUnits = 1
            else
                charUnits = 2
            end
        elseif b1 >= 0xF0 then
            charLen = 4
            charUnits = 2
        end
        if (pos + charLen - 1) > len then
            break
        end
        if (units + charUnits) > limit then
            break
        end
        units = units + charUnits
        endPos = pos + charLen - 1
        pos = pos + charLen
    end
    if endPos <= 0 then
        return ""
    end
    return string.sub(utf8Str, 1, endPos)
end

local function NormalizeBookTitleLineW(lineW)
    if not lineW or lineW == L"" then return nil end
    local repairedW = lineW
    if Artemis and Artemis.RepairUtf8MojibakeW and type(repairedW) == "wstring" then
        repairedW = Artemis.RepairUtf8MojibakeW(repairedW) or repairedW
    end
    local s = (Artemis and Artemis.S) and Artemis.S(repairedW) or tostring(repairedW)
    s = TrimBookTitleUtf8(s)
    if s == "" then return nil end
    if IsBoilerplateBookOplLine(s) then return nil end

    -- Strip optional "Runebook: " / "Runic Atlas: " prefix (e.g. when server combines title on line 1)
    local stripped = s
    stripped = stripped:gsub("^ルニックアトラス[%s:：%-]+", "")
    stripped = stripped:gsub("^ルーンブック[%s:：%-]+", "")
    stripped = stripped:gsub("^[Aa]%s+[Rr]unic%s+[Aa]tlas[%s:：%-]+", "")
    stripped = stripped:gsub("^[Rr]unic%s+[Aa]tlas[%s:：%-]+", "")
    stripped = stripped:gsub("^[Aa]%s+[Rr]unebook[%s:：%-]+", "")
    stripped = stripped:gsub("^[Rr]unebook[%s:：%-]+", "")
    stripped = TrimBookTitleUtf8(stripped)
    if stripped == "" or IsBoilerplateBookOplLine(stripped) then
        return nil
    end
    -- [BUG-556] Keep only leading characters within 6 half-width units (6 ASCII / 3 full-width JP)
    stripped = TrimBookTitleUtf8(ContainerWindow.TruncateBookTitleForSlot(stripped, BOOK_TITLE_MAX_UNITS))
    if stripped == "" then
        return nil
    end
    -- Use raw UTF-8 -> UTF-16 converter so user book titles (incl. full-width Japanese) are never altered in EN mode
    if Artemis and Artemis.W_Raw then
        return Artemis.W_Raw(stripped)
    end
    return W(stripped)
end

function ContainerWindow.ExtractBookTitleFromProps(props)
    if not props then return nil end
    local list = props.PropertiesList
    if type(list) ~= "table" or #list == 0 then
        return nil
    end
    local tids = (type(props.PropertiesTids) == "table") and props.PropertiesTids or nil

    -- Pass 1: Highest priority for Cliloc 1042971 (custom description / book title)
    if tids then
        for i = 1, #list do
            local tid = tonumber(tids[i]) or 0
            if tid == 1042971 then
                local titleW = NormalizeBookTitleLineW(list[i])
                if titleW and titleW ~= L"" then
                    return {
                        titleW = titleW,
                        at     = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
                    }
                end
            end
        end
    end

    -- Pass 2: Fallback scan across non-boilerplate OPL lines
    for i = 1, #list do
        local tid = (tids and tonumber(tids[i])) or 0
        if not BOOK_TITLE_IGNORE_TIDS[tid] then
            local titleW = NormalizeBookTitleLineW(list[i])
            if titleW and titleW ~= L"" then
                return {
                    titleW = titleW,
                    at     = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
                }
            end
        end
    end

    -- [BUG-611] Never permanently negative-cache 1-line stub OPLs (e.g. only "Runebook" / "Runic Atlas"
    -- before Blessed / Weight / Charges / Runes lines arrive during login OPL burst).
    if #list < 2 then
        return nil
    end

    -- Confirmed untitled book (2+ OPL lines present with no custom title): negative-cache so we never re-probe in a loop
    return {
        titleW = false,
        at     = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
    }
end

function ContainerWindow.GetItemBookTitle(oid, item, containerId)
    oid = tonumber(oid) or 0
    containerId = tonumber(containerId) or 0
    if oid <= 0 or containerId <= 0 then return nil end
    if not ContainerWindow.IsBookTitleTargetItem(item) then
        return nil
    end
    if not ContainerWindow.GetGridOption("GridBookTitles") then
        return nil
    end

    local cached = ContainerWindow.BookTitleCache and ContainerWindow.BookTitleCache[oid]
    if cached ~= nil then
        if cached.titleW and cached.titleW ~= false and cached.titleW ~= L"" then
            return cached.titleW
        end
        return nil
    end

    -- Reuse live WindowData.ItemProperties or Bridge CachedObjectProps (0 extra OPL packets)
    local liveProps = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid])
        or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[oid])
        or nil
    if liveProps then
        local parsed = ContainerWindow.ExtractBookTitleFromProps(liveProps)
        if parsed then
            ContainerWindow.SetBookTitleCacheEntry(oid, parsed)
            if parsed.titleW and parsed.titleW ~= false and parsed.titleW ~= L"" then
                return parsed.titleW
            end
            return nil
        end
    end

    -- Queue throttled zero-leak async OPL probe for open containers
    if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[containerId] and ContainerWindow.EnqueueChargeOpl then
        ContainerWindow.EnqueueChargeOpl(oid, containerId, false, 0, false, true)
    end
    return nil
end

function ContainerWindow.InvalidateBookTitleCache(oid, shouldReprobe)
    oid = tonumber(oid) or 0
    if oid > 0 then
        ContainerWindow.SetBookTitleCacheEntry(oid, nil)
        if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
            pcall(ItemProperties.InvalidateObjectPropsCache, oid, "rename")
        end
        if shouldReprobe ~= false then
            local loc = ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[oid]
            local cid = loc and tonumber(loc.containerId) or 0
            if cid <= 0 and ContainerWindow.OpenContainers and ContainerWindow.RegisteredItems then
                for openCid, _ in pairs(ContainerWindow.OpenContainers) do
                    if ContainerWindow.RegisteredItems[openCid] and ContainerWindow.RegisteredItems[openCid][oid] then
                        cid = openCid
                        break
                    end
                end
            end
            if cid > 0 and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cid] then
                if ContainerWindow.EnqueueChargeOpl then
                    ContainerWindow.EnqueueChargeOpl(oid, cid, false, 0, false, true)
                end
                if ContainerWindow.UpdateObject then
                    ContainerWindow.UpdateObject("ContainerWindow_" .. cid, oid)
                end
            end
        end
        return
    end

    -- Fallback when caller could not resolve book serial: refresh only open Runebook / Runic Atlas slots
    if ContainerWindow.OpenContainers and ContainerWindow.RegisteredItems then
        for openCid, _ in pairs(ContainerWindow.OpenContainers) do
            local reg = ContainerWindow.RegisteredItems[openCid]
            if reg then
                for itemId, _ in pairs(reg) do
                    local obj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
                    if ContainerWindow.IsBookTitleTargetItem(obj) then
                        ContainerWindow.SetBookTitleCacheEntry(itemId, nil)
                        if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
                            pcall(ItemProperties.InvalidateObjectPropsCache, itemId, "rename")
                        end
                        if shouldReprobe ~= false and ContainerWindow.EnqueueChargeOpl then
                            ContainerWindow.EnqueueChargeOpl(itemId, openCid, false, 0, false, true)
                        end
                    end
                end
            end
        end
    end
end

function ContainerWindow.ScheduleBookTitleReprobe(oid, delaySec)
    oid = tonumber(oid) or 0
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    local wait = tonumber(delaySec) or 0.65
    if wait < 0.1 then wait = 0.1 end
    ContainerWindow.PendingBookTitleReprobes = ContainerWindow.PendingBookTitleReprobes or {}
    if oid > 0 then
        ContainerWindow.PendingBookTitleReprobes[oid] = {
            oid = oid,
            at  = now + wait,
        }
    else
        ContainerWindow.PendingBookTitleReprobes[0] = {
            oid = 0,
            at  = now + wait,
        }
    end
end

function ContainerWindow.SnapshotPlayerSubBagItems(containerId, allowTempObjInfoReg)
    containerId = tonumber(containerId) or 0
    if containerId <= 0 then return end
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
    if not cData or not cData.ContainedItems then
        return
    end
    local numItems = tonumber(cData.numItems) or #cData.ContainedItems or 0

    -- BUG-398: Maintain exact direct-children set for player primary backpack (defines tier-2 sub-bags)
    if ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(containerId) then
        local prevSet = ContainerWindow.KnownBackpackDirectChildren or {}
        local newSet  = {}
        local changed = false
        for i = 1, numItems do
            local entry = cData.ContainedItems[i]
            local oid = entry and tonumber(entry.objectId) or 0
            if oid > 0 then
                newSet[oid] = true
                if not prevSet[oid] then changed = true end
            end
        end
        if not changed then
            for oid, _ in pairs(prevSet) do
                if not newSet[oid] then
                    changed = true
                    break
                end
            end
        end
        ContainerWindow.KnownBackpackDirectChildren = newSet
        if changed then
            ContainerWindow.PlayerSubBagChangeSeq = (ContainerWindow.PlayerSubBagChangeSeq or 0) + 1
        end
        return
    end

    -- [BUG-646 Layer 3] Protect equipped containers (EQPOS_WAIST=12 First Aid Belt / EQPOS_CAPE=17 Quiver)
    -- even when DoesPlayerHaveItem(containerId) returns false on equipped slots!
    local isEquippedSubCont = false
    if WindowData and WindowData.PlayerEquipmentSlot then
        local waistPos = (EquipmentData and EquipmentData.EQPOS_WAIST) or 12
        local capePos  = (EquipmentData and EquipmentData.EQPOS_CAPE)  or 17
        local wSlot = WindowData.PlayerEquipmentSlot[waistPos]
        local cSlot = WindowData.PlayerEquipmentSlot[capePos]
        if (wSlot and tonumber(wSlot.objectId) == containerId)
            or (cSlot and tonumber(cSlot.objectId) == containerId)
        then
            isEquippedSubCont = true
        end
    end

    if not isEquippedSubCont and not (DoesPlayerHaveItem and DoesPlayerHaveItem(containerId)) then
        if ContainerWindow.KnownPlayerSubBagItems and ContainerWindow.KnownPlayerSubBagItems[containerId] ~= nil then
            ContainerWindow.KnownPlayerSubBagItems[containerId] = nil
            ContainerWindow.PlayerSubBagChangeSeq = (ContainerWindow.PlayerSubBagChangeSeq or 0) + 1
        end
        return
    end

    local prevList = ContainerWindow.KnownPlayerSubBagItems[containerId]
    local items = {}
    local changed = (type(prevList) ~= "table") or (#prevList ~= numItems)
    for i = 1, numItems do
        local entry = cData.ContainedItems[i]
        local oid = entry and tonumber(entry.objectId) or 0
        if oid > 0 then
            items[#items + 1] = oid
            if not changed and prevList[#items] ~= oid then
                changed = true
            end
            local objInf = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
            local tmpReg = false
            if not objInf and allowTempObjInfoReg == true and WindowData and WindowData.ObjectInfo and RegisterWindowData then
                pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
                objInf = WindowData.ObjectInfo[oid]
                tmpReg = true
            end
            if objInf then
                ContainerWindow.KnownSubBagItemMeta[oid] = {
                    objectType = tonumber(objInf.objectType) or 0,
                    hueId      = tonumber(objInf.hueId) or 0,
                    quantity   = tonumber(objInf.quantity) or 1,
                }
            end
            if tmpReg and UnregisterWindowData then
                local canUnreg = (not ContainerWindow.CanUnregisterObjectInfo) or ContainerWindow.CanUnregisterObjectInfo(oid)
                if canUnreg then
                    pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
                end
            end
        end
    end
    if not changed and type(prevList) == "table" and #prevList ~= #items then
        changed = true
    end
    ContainerWindow.KnownPlayerSubBagItems[containerId] = items
    if changed then
        ContainerWindow.PlayerSubBagChangeSeq = (ContainerWindow.PlayerSubBagChangeSeq or 0) + 1
    end
    -- [BUG-562] Refresh open parent container slot so First Aid Belt / Quiver switches immediately from "~320" to exact count
    if ContainerWindow.OpenContainers and ContainerWindow.RegisteredItems then
        for parentCid, _ in pairs(ContainerWindow.OpenContainers) do
            if parentCid ~= containerId and ContainerWindow.RegisteredItems[parentCid] and ContainerWindow.RegisteredItems[parentCid][containerId] then
                ContainerWindow.UpdateObject("ContainerWindow_" .. parentCid, containerId)
            end
        end
    end
end

local function IsVendorChargeProbeExempt(item)
    if not item then return false end
    local ot = tonumber(item.objectType) or 0
    -- Always allow Scroll of Transcendence (5359), Ninja Belt (10128/10203), Talismans (12120..12123), Smith/Runic Hammers (5091/5092)
    if ot == 5359 or ot == 10128 or ot == 10203 or (ot >= 12120 and ot <= 12123) or ot == 5091 or ot == 5092 then
        return true
    end
    local nameW = item.name
    if nameW and nameW ~= L"" then
        local s = (Artemis and Artemis.S and Artemis.S(nameW)) or (WStringToString and WStringToString(nameW)) or ""
        if s ~= "" then
            local low = string.lower(s)
            if string.find(s, "タリスマン", 1, true)
                or string.find(low, "talisman", 1, true)
                or string.find(s, "ルニック", 1, true)
                or string.find(low, "runic", 1, true)
                or string.find(s, "超越", 1, true)
                or string.find(low, "transcendence", 1, true)
                or string.find(s, "忍者", 1, true)
                or string.find(low, "ninja", 1, true)
            then
                return true
            end
        end
    end
    return false
end

local function ShouldSkipChargeProbe(oid, item, containerId)
    if not oid or oid == 0 then return true end
    if item and (tonumber(item.quantity) or 1) > 1 then return true end
    if ItemProperties and ItemProperties.IsKnownConsumableOrStackable and ItemProperties.IsKnownConsumableOrStackable(item) then
        return true
    end
    if item and ContainerWindow.ClassifyItemVisualCategory and ContainerWindow.ClassifyItemVisualCategory(item, oid) == "container" then
        return true
    end
    -- [BUG-404] Allow VendorContainers for SoT / charged items, while pre-skipping obvious non-chargeable equipment (weapons/armor/clothes/jewelry)
    if containerId and ContainerWindow.VendorContainers and ContainerWindow.VendorContainers[containerId] then
        if item and not IsVendorChargeProbeExempt(item)
            and ItemProperties and ItemProperties.IsEquipmentByNameOrType
            and ItemProperties.IsEquipmentByNameOrType(item)
        then
            return true
        end
    end
    return false
end

local function SafeReleaseChargeInFlight(oid)
    local req = ContainerWindow.ChargeInFlight and ContainerWindow.ChargeInFlight[oid]
    if not req then return end
    ContainerWindow.ChargeInFlight[oid] = nil
    ContainerWindow.ChargeInFlightCount = math.max(0, (ContainerWindow.ChargeInFlightCount or 1) - 1)
    if req.registeredByUs and WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid] then
        local isHovered = (WindowData.ItemProperties.CurrentHover == oid)
        local isPinned  = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(oid))
            or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[oid] ~= nil)
        local ownedByBridge = (ItemProperties and ItemProperties.BridgeOwnedProps and ItemProperties.BridgeOwnedProps[oid] == true)
        if not isHovered and not isPinned and ownedByBridge and UnregisterWindowData then
            ItemProperties.BridgeOwnedProps[oid] = nil
            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
        end
    end
end

function ContainerWindow.ReleaseChargeQueueForContainer(containerId, keepAllowClosed)
    if not containerId or containerId == 0 then return end
    if ContainerWindow.ChargeInFlight then
        for oid, req in pairs(ContainerWindow.ChargeInFlight) do
            if req and req.containerId == containerId and not (keepAllowClosed and req.allowClosed) then
                SafeReleaseChargeInFlight(oid)
            end
        end
    end
    if ContainerWindow.ChargeQueued then
        for oid, qInfo in pairs(ContainerWindow.ChargeQueued) do
            local qCid = (type(qInfo) == "table") and qInfo.containerId or qInfo
            local qAllow = (type(qInfo) == "table") and (qInfo.allowClosed == true) or false
            if qCid == containerId and not (keepAllowClosed and qAllow) then
                ContainerWindow.ChargeQueued[oid] = nil
            end
        end
    end
    if ContainerWindow.PendingChargeReprobes then
        for oid, req in pairs(ContainerWindow.PendingChargeReprobes) do
            if req and req.containerId == containerId then
                ContainerWindow.PendingChargeReprobes[oid] = nil
            end
        end
    end
    -- [BUG-496] Sweep unowned entries from ProtectCache on container close to keep memory bounded
    if not keepAllowClosed and ContainerWindow.ProtectCache and (ContainerWindow.ProtectCacheCount or 0) > 0 and DoesPlayerHaveItem then
        local openConts = ContainerWindow.OpenContainers or {}
        local locMap    = ContainerWindow.ItemLocationMap or {}
        for oid, _ in pairs(ContainerWindow.ProtectCache) do
            local loc = locMap[oid]
            local inOtherOpen = (loc and loc.containerId and loc.containerId ~= containerId and openConts[loc.containerId] ~= nil)
            if not inOtherOpen and DoesPlayerHaveItem(oid) ~= true then
                ContainerWindow.SetProtectCacheEntry(oid, nil)
            end
        end
    end
    -- [BUG-555] Sweep unowned entries from BookTitleCache on container close to keep memory bounded
    if not keepAllowClosed and ContainerWindow.BookTitleCache and (ContainerWindow.BookTitleCacheCount or 0) > 0 and DoesPlayerHaveItem then
        local openConts = ContainerWindow.OpenContainers or {}
        local locMap    = ContainerWindow.ItemLocationMap or {}
        for oid, _ in pairs(ContainerWindow.BookTitleCache) do
            local loc = locMap[oid]
            local inOtherOpen = (loc and loc.containerId and loc.containerId ~= containerId and openConts[loc.containerId] ~= nil)
            if not inOtherOpen and DoesPlayerHaveItem(oid) ~= true then
                ContainerWindow.SetBookTitleCacheEntry(oid, nil)
            end
        end
    end
    -- [BUG-629] Sweep unowned SubContCountCache / ConfirmedSubContainers entries no longer in any open container
    -- (Preserves closed sub-container's own entry while its parent container remains open!)
    if not keepAllowClosed and DoesPlayerHaveItem then
        local openConts = ContainerWindow.OpenContainers or {}
        local locMap    = ContainerWindow.ItemLocationMap or {}
        if ContainerWindow.SubContCountCache and (ContainerWindow.SubContCountCacheCount or 0) > 0 then
            for oid, _ in pairs(ContainerWindow.SubContCountCache) do
                local loc = locMap[oid]
                local inOtherOpen = (oid ~= containerId and openConts[oid] ~= nil)
                    or (loc and loc.containerId and loc.containerId ~= containerId and openConts[loc.containerId] ~= nil)
                if not inOtherOpen and DoesPlayerHaveItem(oid) ~= true then
                    ContainerWindow.SetSubContCountCacheEntry(oid, nil)
                end
            end
        end
        if ContainerWindow.ConfirmedSubContainers and (ContainerWindow.ConfirmedSubContainersCount or 0) > 0 then
            for oid, _ in pairs(ContainerWindow.ConfirmedSubContainers) do
                local loc = locMap[oid]
                local inOtherOpen = (oid ~= containerId and openConts[oid] ~= nil)
                    or (loc and loc.containerId and loc.containerId ~= containerId and openConts[loc.containerId] ~= nil)
                if not inOtherOpen and DoesPlayerHaveItem(oid) ~= true then
                    ContainerWindow.ConfirmedSubContainers[oid] = nil
                    ContainerWindow.ConfirmedSubContainersCount = math.max(0, (ContainerWindow.ConfirmedSubContainersCount or 1) - 1)
                end
            end
        end
    end
    -- [BUG-629 / BUG-630] Clean up PendingSubContProps & SilentSubContQueue belonging to this closed container immediately
    if ContainerWindow.PendingSubContProps then
        for oid, req in pairs(ContainerWindow.PendingSubContProps) do
            if req and req.containerId == containerId then
                if req.registeredByUs ~= false then
                    SafeReleaseSubContProp(oid)
                end
                ContainerWindow.PendingSubContProps[oid] = nil
            end
        end
    end
    if ContainerWindow.CancelSilentSubContProbesForContainer then
        ContainerWindow.CancelSilentSubContProbesForContainer(containerId)
    end
end

function ContainerWindow.EnqueueChargeOpl(oid, containerId, allowClosed, retries, forProtect, forBookTitle)
    if not oid or oid == 0 or not containerId or containerId == 0 then return end
    local wantProtect   = (forProtect == true)
    local wantBookTitle = (forBookTitle == true)
    local numRetries    = tonumber(retries) or 0
    if ContainerWindow.ChargeInFlight[oid] then
        if wantProtect then
            ContainerWindow.ChargeInFlight[oid].forProtect = true
        end
        if wantBookTitle then
            ContainerWindow.ChargeInFlight[oid].forBookTitle = true
        end
        return
    end
    if ContainerWindow.ChargeQueued[oid] then
        if wantProtect then
            ContainerWindow.ChargeQueued[oid].forProtect = true
        end
        if wantBookTitle then
            local wasPrioritized = (ContainerWindow.ChargeQueued[oid].forBookTitle == true)
            ContainerWindow.ChargeQueued[oid].forBookTitle = true
            -- [BUG-611] Promote already-queued normal item to book-title priority queue when flagged forBookTitle
            if not wasPrioritized then
                ContainerWindow.BookTitlePriorityQueue = ContainerWindow.BookTitlePriorityQueue or {}
                ContainerWindow.BookTitlePriorityQueue[#ContainerWindow.BookTitlePriorityQueue + 1] = {
                    oid          = oid,
                    containerId  = containerId,
                    allowClosed  = (allowClosed == true) or (ContainerWindow.ChargeQueued[oid].allowClosed == true),
                    retries      = numRetries,
                    forProtect   = (ContainerWindow.ChargeQueued[oid].forProtect == true),
                    forBookTitle = true,
                }
            end
        end
        return
    end
    local allow = (allowClosed == true)
    if allow then
        ContainerWindow._HadSilentChargeProbes = true
    end
    ContainerWindow.ChargeQueued[oid] = {
        containerId  = containerId,
        allowClosed  = allow,
        forProtect   = wantProtect,
        forBookTitle = wantBookTitle,
    }
    local entry = {
        oid          = oid,
        containerId  = containerId,
        allowClosed  = allow,
        retries      = numRetries,
        forProtect   = wantProtect,
        forBookTitle = wantBookTitle,
    }
    if wantBookTitle then
        -- [BUG-611] Prioritize Runebook / Runic Atlas title probes ahead of bulk backpack items during login burst
        ContainerWindow.BookTitlePriorityQueue = ContainerWindow.BookTitlePriorityQueue or {}
        ContainerWindow.BookTitlePriorityQueue[#ContainerWindow.BookTitlePriorityQueue + 1] = entry
    else
        ContainerWindow.ChargeQueueList[#ContainerWindow.ChargeQueueList + 1] = entry
    end
end

function ContainerWindow.QueueSilentSubBagChargeProbes(containerId)
    containerId = tonumber(containerId) or 0
    if containerId <= 0 then return 0 end
    if not (DoesPlayerHaveItem and DoesPlayerHaveItem(containerId)) then return 0 end

    local itemIds = {}
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
    if cData and cData.ContainedItems then
        local numItems = tonumber(cData.numItems) or #cData.ContainedItems or 0
        for i = 1, numItems do
            local ent = cData.ContainedItems[i]
            local oid = ent and tonumber(ent.objectId) or 0
            if oid > 0 then itemIds[#itemIds + 1] = oid end
        end
    elseif ContainerWindow.KnownPlayerSubBagItems and type(ContainerWindow.KnownPlayerSubBagItems[containerId]) == "table" then
        itemIds = ContainerWindow.KnownPlayerSubBagItems[containerId]
    end

    local metaTbl = ContainerWindow.KnownSubBagItemMeta or {}
    local queuedCount = 0
    for i = 1, #itemIds do
        local oid = tonumber(itemIds[i]) or 0
        if oid > 0 and ContainerWindow.ChargeCache[oid] == nil and not ContainerWindow.ChargeInFlight[oid] and not ContainerWindow.ChargeQueued[oid] then
            local itemMeta = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or metaTbl[oid]
            if itemMeta and not ShouldSkipChargeProbe(oid, itemMeta, containerId) then
                ContainerWindow.EnqueueChargeOpl(oid, containerId, true)
                queuedCount = queuedCount + 1
            end
        end
    end
    return queuedCount
end

function ContainerWindow.GetItemChargeDisplay(oid, item, containerId)
    if not oid or oid == 0 then
        return nil, nil
    end
    if item and (tonumber(item.quantity) or 1) > 1 then
        return nil, nil
    end
    -- [BUG-404] Check ChargeCache BEFORE ShouldSkipChargeProbe so already-hovered/cached items always render!
    local cached = ContainerWindow.ChargeCache[oid]
    if cached ~= nil then
        if cached.charges ~= false and cached.charges ~= nil then
            return cached.charges, "charge"
        end
        if cached.transcendencePoints ~= false and cached.transcendencePoints ~= nil then
            return cached.transcendencePoints, "sot"
        end
        return nil, nil
    end
    if ShouldSkipChargeProbe(oid, item, containerId) then
        return nil, nil
    end
    if ItemProperties and ItemProperties.TryPeekHotbarItemDisplayInfo then
        local peek = ItemProperties.TryPeekHotbarItemDisplayInfo(oid, item)
        if peek and peek.ready then
            ContainerWindow.SetChargeCacheEntry(oid, {
                charges             = (peek.charges ~= nil) and peek.charges or false,
                chargeTid           = peek.chargeTid,
                transcendencePoints = (peek.transcendencePoints ~= nil) and peek.transcendencePoints or false,
                at                  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
            })
            if peek.charges ~= nil then
                return peek.charges, "charge"
            end
            if peek.transcendencePoints ~= nil then
                return peek.transcendencePoints, "sot"
            end
            return nil, nil
        end
    end
    if containerId and containerId ~= 0 and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[containerId] then
        ContainerWindow.EnqueueChargeOpl(oid, containerId)
    end
    return nil, nil
end

function ContainerWindow.ScheduleItemChargeReprobe(oid, containerId)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    local cached = ContainerWindow.ChargeCache and ContainerWindow.ChargeCache[oid]
    local hasKnownCharge = (cached ~= nil and cached.charges ~= false)
    if not hasKnownCharge and ItemProperties and ItemProperties._HotbarDisplayInfoCache then
        local hc = ItemProperties._HotbarDisplayInfoCache[oid]
        if hc and hc.info and hc.info.charges ~= nil then
            hasKnownCharge = true
        end
    end
    if not hasKnownCharge then return end
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    ContainerWindow.PendingChargeReprobes[oid] = {
        containerId = containerId,
        at          = now + 0.35,
    }
    if HotbarSystem and HotbarSystem.ScheduleSlotChargeRefresh then
        pcall(HotbarSystem.ScheduleSlotChargeRefresh, nil, oid)
    end
end

function ContainerWindow.OnItemOplArrived(oid, liveData)
    oid = tonumber(oid) or 0
    if oid <= 0 then return end
    local inFlightReq = ContainerWindow.ChargeInFlight and ContainerWindow.ChargeInFlight[oid]
    local loc = ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[oid]
    local targetCid = (inFlightReq and inFlightReq.containerId) or (loc and loc.containerId) or nil
    if not inFlightReq and not (targetCid and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[targetCid]) then
        return
    end
    local props = liveData or (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid])
    if not props or not ((props.PropertiesTids and #props.PropertiesTids > 0) or (props.PropertiesList and #props.PropertiesList > 0)) then
        return
    end
    local itemObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
    local isPlayerOwned = (DoesPlayerHaveItem and DoesPlayerHaveItem(oid) == true)
        or (inFlightReq and inFlightReq.allowClosed == true)
    local inPlayerBp = (targetCid and ContainerWindow.IsInPlayerBackpackHierarchy
        and ContainerWindow.IsInPlayerBackpackHierarchy(targetCid)) == true

    -- [BUG-496] Update Backpack Insured / Blessed protection cache & detect state delta
    local protectChanged = false
    if isPlayerOwned or inPlayerBp then
        local newProtect = ExtractProtectionFlagsFromProps(props)
        if newProtect then
            local prevProtect = ContainerWindow.ProtectCache and ContainerWindow.ProtectCache[oid]
            ContainerWindow.SetProtectCacheEntry(oid, newProtect)
            if prevProtect == nil then
                if (not newProtect.isCursed) and (newProtect.isInsured or newProtect.isBlessed) then
                    protectChanged = true
                end
            elseif prevProtect.isInsured ~= newProtect.isInsured
                or prevProtect.isBlessed ~= newProtect.isBlessed
                or prevProtect.isCursed ~= newProtect.isCursed
            then
                protectChanged = true
            end
        end
    end

    -- [BUG-555 / BUG-611] Update Runebook / Runic Atlas title cache & guard against early release on stub/tids-only OPL
    local bookTitleChanged = false
    local bookTitlePending = false
    if (inFlightReq and inFlightReq.forBookTitle)
        or (ContainerWindow.IsBookTitleTargetItem and ContainerWindow.IsBookTitleTargetItem(itemObj))
    then
        local newBook = ContainerWindow.ExtractBookTitleFromProps and ContainerWindow.ExtractBookTitleFromProps(props) or nil
        if newBook then
            local prevBook = ContainerWindow.BookTitleCache and ContainerWindow.BookTitleCache[oid]
            ContainerWindow.SetBookTitleCacheEntry(oid, newBook)
            if prevBook == nil then
                if newBook.titleW and newBook.titleW ~= false and newBook.titleW ~= L"" then
                    bookTitleChanged = true
                end
            elseif prevBook.titleW ~= newBook.titleW then
                bookTitleChanged = true
            end
        elseif inFlightReq and inFlightReq.forBookTitle
            and (not ContainerWindow.BookTitleCache or ContainerWindow.BookTitleCache[oid] == nil)
        then
            bookTitlePending = true
        end
    end

    -- [BUG-629] Immediately reflect sub-container count & confirmed container border on ANY OPL arrival (hover or async)
    local subContChanged = false
    if ItemProperties and ItemProperties.ResolveSpecialContainerCount then
        local spCnt, spText, spKind = ItemProperties.ResolveSpecialContainerCount(oid, props, itemObj)
        if spCnt ~= nil then
            local wasConfirmed = (ContainerWindow.ConfirmedSubContainers and ContainerWindow.ConfirmedSubContainers[oid] ~= nil)
            local prevSub = ContainerWindow.SubContCountCache and ContainerWindow.SubContCountCache[oid]
            ContainerWindow.MarkConfirmedSubContainer(oid)
            ContainerWindow.SetSubContCountCacheEntry(oid, {
                count = spCnt,
                text  = spText,
                kind  = spKind or "container",
                at    = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
            })
            if (not wasConfirmed)
                or (prevSub == nil)
                or (prevSub.count ~= spCnt)
                or (prevSub.text ~= spText)
            then
                subContChanged = true
            end
            if ContainerWindow.PendingSubContProps and ContainerWindow.PendingSubContProps[oid] then
                local pendReq = ContainerWindow.PendingSubContProps[oid]
                ContainerWindow.PendingSubContProps[oid] = nil
                if pendReq and pendReq.registeredByUs ~= false and not inFlightReq then
                    SafeReleaseSubContProp(oid)
                end
            end
        end
    end

    local info = (ItemProperties and ItemProperties.ParseHotbarDisplayInfoFromProps)
        and ItemProperties.ParseHotbarDisplayInfoFromProps(oid, props, itemObj)
        or nil
    if info and info.ready then
        local prev = ContainerWindow.ChargeCache[oid]
        local newVal = (info.charges ~= nil) and info.charges or false
        local newSot = (info.transcendencePoints ~= nil) and info.transcendencePoints or false
        ContainerWindow.SetChargeCacheEntry(oid, {
            charges             = newVal,
            chargeTid           = info.chargeTid,
            transcendencePoints = newSot,
            at                  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
        })
        -- [BUG-398 / BUG-404] Deep OPL snapshot & Hotbar cache update ONLY for player-owned / silent-scan items
        -- (Non-owned vendor/secure items keep only the tiny scalar ChargeCache entry to prevent VA memory bloat)
        local snapProps = nil
        if isPlayerOwned then
            snapProps = (ItemProperties and ItemProperties.CacheObjectPropsSnapshot)
                and ItemProperties.CacheObjectPropsSnapshot(oid, props)
                or nil
            if ItemProperties and ItemProperties._HotbarDisplayInfoCache then
                ItemProperties._HotbarDisplayInfoCache[oid] = {
                    propsRef = snapProps or props,
                    info     = info,
                }
            end
        end
        if inFlightReq and not bookTitlePending then
            SafeReleaseChargeInFlight(oid)
        end
        if isPlayerOwned
            and (newVal ~= false or newSot ~= false or (inFlightReq and inFlightReq.allowClosed))
            and HotbarSystem and HotbarSystem.OnItemOplArrived
        then
            pcall(HotbarSystem.OnItemOplArrived, oid, snapProps or props)
        end
        if targetCid and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[targetCid]
            and ContainerWindow.RegisteredItems and ContainerWindow.RegisteredItems[targetCid]
            and ContainerWindow.RegisteredItems[targetCid][oid]
        then
            local hadPrev = (prev ~= nil) and (prev.charges ~= false or (prev.transcendencePoints ~= nil and prev.transcendencePoints ~= false))
            if newVal ~= false or newSot ~= false or hadPrev or protectChanged or bookTitleChanged or subContChanged then
                ContainerWindow.UpdateObject("ContainerWindow_" .. targetCid, oid)
            end
        end
    elseif inFlightReq then
        if not bookTitlePending then
            SafeReleaseChargeInFlight(oid)
        end
        if (protectChanged or bookTitleChanged or subContChanged) and targetCid and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[targetCid]
            and ContainerWindow.RegisteredItems and ContainerWindow.RegisteredItems[targetCid]
            and ContainerWindow.RegisteredItems[targetCid][oid]
        then
            ContainerWindow.UpdateObject("ContainerWindow_" .. targetCid, oid)
        end
    elseif (protectChanged or bookTitleChanged or subContChanged) and targetCid and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[targetCid]
        and ContainerWindow.RegisteredItems and ContainerWindow.RegisteredItems[targetCid]
        and ContainerWindow.RegisteredItems[targetCid][oid]
    then
        ContainerWindow.UpdateObject("ContainerWindow_" .. targetCid, oid)
    end
end

-- [BUG-611] One-shot post-login safety net: re-queue any still-unresolved book titles in open containers
-- once the initial login OPL burst settles (0.00ms no-op once completed).
function ContainerWindow.SweepUnresolvedBookTitlesOnce(now)
    if ContainerWindow._PostLoginBookTitleSwept then return 0 end
    if (tonumber(now) or 0) < 5.5 then return 0 end
    local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
    if pid <= 0 then return 0 end
    if not ContainerWindow.OpenContainers or next(ContainerWindow.OpenContainers) == nil then
        if (tonumber(now) or 0) >= 12.0 then
            ContainerWindow._PostLoginBookTitleSwept = true
        end
        return 0
    end
    ContainerWindow._PostLoginBookTitleSwept = true
    if not ContainerWindow.GetGridOption or not ContainerWindow.GetGridOption("GridBookTitles") then
        return 0
    end
    local swept = 0
    for cid, _ in pairs(ContainerWindow.OpenContainers) do
        local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
        if cData and type(cData.ContainedItems) == "table" then
            local n = tonumber(cData.numItems) or #cData.ContainedItems or 0
            for i = 1, n do
                local ent = cData.ContainedItems[i]
                local oid = ent and tonumber(ent.objectId) or 0
                if oid > 0
                    and (not ContainerWindow.BookTitleCache or ContainerWindow.BookTitleCache[oid] == nil)
                    and not (ContainerWindow.ChargeInFlight and ContainerWindow.ChargeInFlight[oid])
                    and not (ContainerWindow.ChargeQueued and ContainerWindow.ChargeQueued[oid])
                then
                    local itemObj = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or ent
                    if ContainerWindow.IsBookTitleTargetItem and ContainerWindow.IsBookTitleTargetItem(itemObj) then
                        ContainerWindow.EnqueueChargeOpl(oid, cid, false, 1, false, true)
                        swept = swept + 1
                    end
                end
            end
        end
    end
    return swept
end

function ContainerWindow.StepChargeOplQueue(now)
    local qLen  = #ContainerWindow.ChargeQueueList
    local pqLen = #(ContainerWindow.BookTitlePriorityQueue or {})
    local pqHead = ContainerWindow.BookTitlePriorityHead or 1
    if (ContainerWindow.ChargeInFlightCount or 0) == 0
        and (ContainerWindow.ChargeQueueHead or 1) > qLen
        and pqHead > pqLen
        and next(ContainerWindow.PendingChargeReprobes) == nil
        and next(ContainerWindow.PendingBookTitleReprobes) == nil
    then
        if ContainerWindow._HadSilentChargeProbes then
            ContainerWindow._HadSilentChargeProbes = false
            if HotbarSystem and HotbarSystem.RefreshAllQuantitySlots then
                pcall(HotbarSystem.RefreshAllQuantitySlots)
            end
        end
        return
    end

    -- 1. Trigger delayed re-probes after double-clicking charged tools inside containers
    if next(ContainerWindow.PendingChargeReprobes) ~= nil then
        for oid, req in pairs(ContainerWindow.PendingChargeReprobes) do
            if not req or not req.containerId or not (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[req.containerId]) then
                ContainerWindow.PendingChargeReprobes[oid] = nil
            elseif now >= (req.at or 0) then
                ContainerWindow.PendingChargeReprobes[oid] = nil
                ContainerWindow.SetChargeCacheEntry(oid, nil)
                if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
                    pcall(ItemProperties.InvalidateObjectPropsCache, oid, "reopen")
                end
                ContainerWindow.EnqueueChargeOpl(oid, req.containerId)
            end
        end
    end

    -- 1b. [BUG-555] Trigger delayed re-probes after Runebook / Runic Atlas Rename Book submission
    if ContainerWindow.PendingBookTitleReprobes and next(ContainerWindow.PendingBookTitleReprobes) ~= nil then
        for keyId, req in pairs(ContainerWindow.PendingBookTitleReprobes) do
            if not req or now >= (req.at or 0) then
                ContainerWindow.PendingBookTitleReprobes[keyId] = nil
                if req then
                    ContainerWindow.InvalidateBookTitleCache(req.oid, true)
                end
            end
        end
    end

    -- 2. Reap ready, closed-container (unless allowClosed & player still owns item), or timed-out in-flight OPL probes
    if (ContainerWindow.ChargeInFlightCount or 0) > 0 then
        for oid, req in pairs(ContainerWindow.ChargeInFlight) do
            local alive = false
            if req and req.containerId then
                if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[req.containerId] then
                    alive = true
                elseif req.allowClosed and (not DoesPlayerHaveItem or DoesPlayerHaveItem(oid)) then
                    alive = true
                end
            end
            if not alive then
                SafeReleaseChargeInFlight(oid)
            else
                local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
                if pData and ((pData.PropertiesTids and #pData.PropertiesTids > 0) or (pData.PropertiesList and #pData.PropertiesList > 0)) then
                    ContainerWindow.OnItemOplArrived(oid, pData)
                end
                -- [BUG-611] Check timeout independently (not elseif) so stub/tids-only forBookTitle probes still time out and retry!
                if ContainerWindow.ChargeInFlight[oid] and (now - (req.startedAt or now)) >= CHARGE_OPL_TIMEOUT_SEC then
                    local rCid       = req.containerId
                    local rAllow     = (req.allowClosed == true)
                    local rRetries   = tonumber(req.retries) or 0
                    local rProtect   = (req.forProtect == true)
                    local rBookTitle = (req.forBookTitle == true)
                    local maxRetries = rBookTitle and BOOK_TITLE_OPL_MAX_RETRIES or CHARGE_OPL_MAX_RETRIES
                    SafeReleaseChargeInFlight(oid)
                    if rRetries < maxRetries and rCid then
                        ContainerWindow.EnqueueChargeOpl(oid, rCid, rAllow, rRetries + 1, rProtect, rBookTitle)
                    end
                end
            end
        end
    end

    -- 3. Dispatch up to CHARGE_OPL_BUDGET queued probes while keeping in-flight <= CHARGE_OPL_MAX_INFLIGHT
    -- [BUG-611] Always drain BookTitlePriorityQueue ahead of normal ChargeQueueList
    local dispatched = 0
    local metaTbl = ContainerWindow.KnownSubBagItemMeta or {}
    while dispatched < CHARGE_OPL_BUDGET
        and (ContainerWindow.ChargeInFlightCount or 0) < CHARGE_OPL_MAX_INFLIGHT
        and (
            (ContainerWindow.BookTitlePriorityHead or 1) <= #(ContainerWindow.BookTitlePriorityQueue or {})
            or ContainerWindow.ChargeQueueHead <= #ContainerWindow.ChargeQueueList
        )
    do
        local entry = nil
        if (ContainerWindow.BookTitlePriorityHead or 1) <= #(ContainerWindow.BookTitlePriorityQueue or {}) then
            local pIdx = ContainerWindow.BookTitlePriorityHead or 1
            entry = ContainerWindow.BookTitlePriorityQueue[pIdx]
            ContainerWindow.BookTitlePriorityQueue[pIdx] = nil
            ContainerWindow.BookTitlePriorityHead = pIdx + 1
        else
            entry = ContainerWindow.ChargeQueueList[ContainerWindow.ChargeQueueHead]
            ContainerWindow.ChargeQueueList[ContainerWindow.ChargeQueueHead] = nil
            ContainerWindow.ChargeQueueHead = ContainerWindow.ChargeQueueHead + 1
        end
        if entry and entry.oid and entry.containerId then
            local oid = entry.oid
            local cid = entry.containerId
            local allowClosed = (entry.allowClosed == true)
            local qRec = ContainerWindow.ChargeQueued[oid]
            local stillQueued = (qRec ~= nil)
            local wantProtect   = (entry.forProtect == true) or (type(qRec) == "table" and qRec.forProtect == true)
            local wantBookTitle = (entry.forBookTitle == true) or (type(qRec) == "table" and qRec.forBookTitle == true)
            ContainerWindow.ChargeQueued[oid] = nil
            local targetAlive = (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cid] ~= nil)
                or (allowClosed and (not DoesPlayerHaveItem or DoesPlayerHaveItem(oid)))
            local needCharge    = (ContainerWindow.ChargeCache[oid] == nil)
            local needProtect   = wantProtect and (ContainerWindow.ProtectCache[oid] == nil)
            local needBookTitle = wantBookTitle and (ContainerWindow.BookTitleCache[oid] == nil)
            if stillQueued and targetAlive
                and (needCharge or needProtect or needBookTitle)
                and not ContainerWindow.ChargeInFlight[oid]
            then
                local itemObj = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or metaTbl[oid]
                if needProtect or needBookTitle or not ShouldSkipChargeProbe(oid, itemObj, cid) then
                    local liveData = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid])
                        or ((needProtect or needBookTitle) and ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[oid])
                        or nil
                    local liveBookReady = (not needBookTitle)
                        or (liveData ~= nil and ContainerWindow.ExtractBookTitleFromProps and ContainerWindow.ExtractBookTitleFromProps(liveData) ~= nil)
                    if liveData and liveBookReady and ((liveData.PropertiesTids and #liveData.PropertiesTids > 0) or (liveData.PropertiesList and #liveData.PropertiesList > 0)) then
                        ContainerWindow.OnItemOplArrived(oid, liveData)
                    elseif WindowData and WindowData.ItemProperties and RegisterWindowData then
                        local entryRetries   = tonumber(entry.retries) or 0
                        local existingProps  = WindowData.ItemProperties[oid]
                        local alreadyReg     = (existingProps ~= nil)
                        local registeredByUs = false
                        if not alreadyReg then
                            pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                            if ItemProperties and ItemProperties.BridgeOwnedProps then
                                ItemProperties.BridgeOwnedProps[oid] = true
                            end
                            registeredByUs = true
                        elseif needBookTitle then
                            -- [BUG-611] Empty or 1-line stub shell already exists in WindowData.ItemProperties[oid]:
                            -- safely bounce Unregister -> Register (only if not hovered/pinned) so C++ re-requests 0xD6 OPL.
                            local curList = existingProps.PropertiesList
                            local isEmptyShell = (type(curList) ~= "table" or #curList == 0)
                            local isStubShell  = (type(curList) ~= "table" or #curList < 2)
                            if isEmptyShell or (entryRetries > 0 and isStubShell) then
                                local isHovered = (WindowData.ItemProperties.CurrentHover == oid)
                                local isPinned  = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(oid))
                                    or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[oid] ~= nil)
                                if not isHovered and not isPinned then
                                    if UnregisterWindowData then
                                        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
                                    end
                                    pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                                    if ItemProperties and ItemProperties.BridgeOwnedProps then
                                        ItemProperties.BridgeOwnedProps[oid] = true
                                    end
                                    registeredByUs = true
                                end
                            end
                        end
                        ContainerWindow.ChargeInFlight[oid] = {
                            containerId    = cid,
                            startedAt      = now,
                            registeredByUs = registeredByUs,
                            allowClosed    = allowClosed,
                            retries        = entryRetries,
                            forProtect     = wantProtect,
                            forBookTitle   = wantBookTitle,
                        }
                        ContainerWindow.ChargeInFlightCount = (ContainerWindow.ChargeInFlightCount or 0) + 1
                        dispatched = dispatched + 1
                    end
                end
            end
        end
    end

    if (ContainerWindow.BookTitlePriorityHead or 1) > #(ContainerWindow.BookTitlePriorityQueue or {}) then
        ContainerWindow.BookTitlePriorityQueue = {}
        ContainerWindow.BookTitlePriorityHead  = 1
    end
    if ContainerWindow.ChargeQueueHead > #ContainerWindow.ChargeQueueList then
        ContainerWindow.ChargeQueueList = {}
        ContainerWindow.ChargeQueueHead = 1
    end
    if ContainerWindow._HadSilentChargeProbes
        and (ContainerWindow.ChargeInFlightCount or 0) == 0
        and (ContainerWindow.ChargeQueueHead or 1) > #ContainerWindow.ChargeQueueList
        and (ContainerWindow.BookTitlePriorityHead or 1) > #(ContainerWindow.BookTitlePriorityQueue or {})
    then
        ContainerWindow._HadSilentChargeProbes = false
        if HotbarSystem and HotbarSystem.RefreshAllQuantitySlots then
            pcall(HotbarSystem.RefreshAllQuantitySlots)
        end
    end
end

function ContainerWindow.UpdateObject(windowName, updateId, knownSlotIdx)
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

    -- BUG-575 (PB-08): O(1) slot lookup via knownSlotIdx or ItemLocationMap hint; fall back to linear scan only on miss
    local listIndex = 0
    local gridIndex = 1
    local itemsTbl = cData.ContainedItems
    if knownSlotIdx and itemsTbl[knownSlotIdx] and itemsTbl[knownSlotIdx].objectId == updateId then
        local entry = itemsTbl[knownSlotIdx]
        listIndex = knownSlotIdx
        gridIndex = (entry.gridIndex and entry.gridIndex >= 1) and entry.gridIndex or knownSlotIdx
    else
        local locHint = ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[updateId]
        if locHint and locHint.containerId == containerId and locHint.slotNum then
            local entry = itemsTbl[locHint.slotNum]
            if entry and entry.objectId == updateId then
                listIndex = locHint.slotNum
                gridIndex = (entry.gridIndex and entry.gridIndex >= 1) and entry.gridIndex or listIndex
            end
        end
        if listIndex == 0 then
            for i = 1, (cData.numItems or 0) do
                local entry = itemsTbl[i]
                if entry and entry.objectId == updateId then
                    listIndex = i
                    gridIndex = (entry.gridIndex and entry.gridIndex >= 1) and entry.gridIndex or i
                    break
                end
            end
        end
    end
    if listIndex == 0 then
        return
    end

    ContainerWindow.RegisteredItems[containerId] = ContainerWindow.RegisteredItems[containerId] or {}
    ContainerWindow.RegisteredItems[containerId][updateId] = true
    local item = ContainerWindow.EnsureObjectInfo(updateId, false, true)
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
            local nameCol = { r = 236, g = 242, b = 250 }
            local csMod   = Artemis and Artemis.ContainerSearch
            local cfMod   = Artemis and Artemis.ContainerFilter
            local fltRes  = nil
            if csMod and csMod.IsActiveForContainer and csMod.IsActiveForContainer(containerId) and csMod.EvaluateSlot then
                fltRes = csMod.EvaluateSlot(containerId, updateId, item)
            elseif cfMod and cfMod.EvaluateSlot then
                fltRes = cfMod.EvaluateSlot(containerId, updateId, item)
            end
            local barWin  = rowName .. "FilterBar"
            local rowAlpha = 1.0
            local rowThnCompleted = false
            local rdaMod  = Artemis and Artemis.RareDropAlert
            local rdaHi   = (updateId and updateId ~= 0 and rdaMod and rdaMod.GetSlotHighlight)
                and rdaMod.GetSlotHighlight(containerId, updateId) or nil
            if rdaHi then
                dispName = W("[") .. (rdaHi.badgeW or W("★RARE")) .. W("] ") .. dispName
                nameCol = { r = rdaHi.r, g = rdaHi.g, b = rdaHi.b }
                if DoesWindowNameExist(barWin) then
                    WindowSetTintColor(barWin, rdaHi.r, rdaHi.g, rdaHi.b)
                    WindowSetAlpha(barWin, 0.98)
                    WindowSetShowing(barWin, true)
                end
                rowAlpha = 1.0
                WindowSetAlpha(rowName, rowAlpha)
            elseif fltRes and fltRes.matched then
                if fltRes.badgeW and fltRes.badgeW ~= L"" then
                    dispName = W("[") .. fltRes.badgeW .. W("] ") .. dispName
                end
                nameCol = { r = fltRes.r, g = fltRes.g, b = fltRes.b }
                if DoesWindowNameExist(barWin) then
                    WindowSetTintColor(barWin, fltRes.r, fltRes.g, fltRes.b)
                    WindowSetAlpha(barWin, 0.98)
                    WindowSetShowing(barWin, true)
                end
                rowAlpha = 1.0
                WindowSetAlpha(rowName, rowAlpha)
            else
                local thnMod = Artemis and Artemis.TreasureHuntNavi
                local thnStyle = (updateId and updateId ~= 0 and thnMod and thnMod.GetContainerItemStyle)
                    and thnMod.GetContainerItemStyle(updateId, item.objectType) or nil
                if thnStyle then
                    if thnStyle.badge and thnStyle.badge ~= "" then
                        dispName = W("[" .. tostring(thnStyle.badge) .. "] ") .. dispName
                    end
                    if thnStyle.state == "completed" then
                        nameCol = { r = 145, g = 152, b = 164 }
                        rowAlpha = 0.68
                        rowThnCompleted = true
                        WindowSetAlpha(rowName, rowAlpha)
                    else
                        if thnStyle.tint then
                            nameCol = { r = thnStyle.tint.r or nameCol.r, g = thnStyle.tint.g or nameCol.g, b = thnStyle.tint.b or nameCol.b }
                        end
                        rowAlpha = 1.0
                        WindowSetAlpha(rowName, rowAlpha)
                    end
                    if DoesWindowNameExist(barWin) then
                        if thnStyle.borderColor then
                            WindowSetTintColor(barWin, thnStyle.borderColor.r or 180, thnStyle.borderColor.g or 180, thnStyle.borderColor.b or 180)
                            WindowSetAlpha(barWin, 0.90)
                            WindowSetShowing(barWin, true)
                        else
                            WindowSetShowing(barWin, false)
                        end
                    end
                elseif fltRes and (not fltRes.pending) and fltRes.dimmed == true then
                    if fltRes.excluded and fltRes.badgeW and fltRes.badgeW ~= L"" then
                        dispName = W("[") .. fltRes.badgeW .. W("] ") .. dispName
                        nameCol = { r = 138, g = 150, b = 168 }
                    end
                    if DoesWindowNameExist(barWin) then
                        WindowSetShowing(barWin, false)
                    end
                    rowAlpha = 0.30
                    WindowSetAlpha(rowName, rowAlpha)
                else
                    if DoesWindowNameExist(barWin) then
                        WindowSetShowing(barWin, false)
                    end
                    rowAlpha = 1.0
                    WindowSetAlpha(rowName, rowAlpha)
                end
            end
            -- [BUG-387 / BUG-396] Append charge count or Scroll of Transcendence points (0.1-5.0) in List view
            if (tonumber(item.quantity) or 1) <= 1 and ContainerWindow.GetItemChargeDisplay then
                local listChg, listKind = ContainerWindow.GetItemChargeDisplay(updateId, item, containerId)
                if listChg ~= nil then
                    if listKind == "sot" then
                        dispName = dispName .. W(" (" .. string.format("%.1f", listChg) .. ")")
                    else
                        dispName = dispName .. W(" (" .. tostring(listChg) .. ")")
                    end
                end
            end
            if ContainerWindow.ApplyItemBackGlow then
                ContainerWindow.ApplyItemBackGlow(rowName, true, rowAlpha, false, rowThnCompleted)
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

            local qtyLbl = sockName .. "Quantity"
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
                LabelSetTextColor(qtyLbl, 255, 224, 110)
                LabelSetText(qtyLbl, towstring(item.quantity))
                if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
                    Artemis.UI.ForceLabelColor(qtyLbl, 255, 224, 110, false)
                end
            else
                if DoesWindowNameExist(iconName .. "Multi") then
                    WindowSetShowing(iconName .. "Multi", false)
                end
                local subCnt, subText = ContainerWindow.GetSubContainerItemCount(updateId, item, containerId)
                if subCnt ~= nil then
                    LabelSetTextColor(qtyLbl, 255, 224, 110)
                    LabelSetText(qtyLbl, towstring(subText or tostring(subCnt)))
                    if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
                        Artemis.UI.ForceLabelColor(qtyLbl, 255, 224, 110, false)
                    end
                else
                    local chgVal, chgKind = nil, nil
                    if ContainerWindow.GetItemChargeDisplay then
                        chgVal, chgKind = ContainerWindow.GetItemChargeDisplay(updateId, item, containerId)
                    end
                    if chgVal ~= nil then
                        if chgKind == "sot" then
                            local sr, sg, sb = 145, 255, 195 -- Bright mint green for Scroll of Transcendence points (0.1-5.0)
                            LabelSetTextColor(qtyLbl, sr, sg, sb)
                            LabelSetText(qtyLbl, towstring(string.format("%.1f", chgVal)))
                            if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
                                Artemis.UI.ForceLabelColor(qtyLbl, sr, sg, sb, false)
                            end
                        else
                            local cr, cg, cb = 115, 232, 255 -- Cyan for remaining charges
                            if chgVal <= 0 then
                                cr, cg, cb = 215, 165, 115 -- Muted amber/orange for 0 charges
                            end
                            LabelSetTextColor(qtyLbl, cr, cg, cb)
                            LabelSetText(qtyLbl, towstring(chgVal))
                            if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
                                Artemis.UI.ForceLabelColor(qtyLbl, cr, cg, cb, false)
                            end
                        end
                    else
                        LabelSetText(qtyLbl, L"")
                    end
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
    if ContainerWindow.PendingObjectInfo then
        ContainerWindow.PendingObjectInfo[updateId] = nil
    end

    if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[updateId] then
        ContainerWindow.UpdateContainerHeaderIcon(updateId)
    end

    -- [BUG-387 / BUG-398 / BUG-496 / BUG-555 / BUG-629] Invalidate cached charge, protection badge, book title, sub-container count & OPL snapshot on live ObjectInfo update
    local hadSubContCache = (ContainerWindow.SubContCountCache and ContainerWindow.SubContCountCache[updateId] ~= nil)
    if (ContainerWindow.ChargeCache and ContainerWindow.ChargeCache[updateId] ~= nil)
        or (ContainerWindow.ProtectCache and ContainerWindow.ProtectCache[updateId] ~= nil)
        or (ContainerWindow.BookTitleCache and ContainerWindow.BookTitleCache[updateId] ~= nil)
        or hadSubContCache
    then
        if ContainerWindow.SetChargeCacheEntry then
            ContainerWindow.SetChargeCacheEntry(updateId, nil)
        elseif ContainerWindow.ChargeCache then
            ContainerWindow.ChargeCache[updateId] = nil
        end
        if ContainerWindow.SetProtectCacheEntry then
            ContainerWindow.SetProtectCacheEntry(updateId, nil)
        elseif ContainerWindow.ProtectCache then
            ContainerWindow.ProtectCache[updateId] = nil
        end
        if ContainerWindow.SetBookTitleCacheEntry then
            ContainerWindow.SetBookTitleCacheEntry(updateId, nil)
        elseif ContainerWindow.BookTitleCache then
            ContainerWindow.BookTitleCache[updateId] = nil
        end
        if hadSubContCache and ContainerWindow.SetSubContCountCacheEntry then
            ContainerWindow.SetSubContCountCacheEntry(updateId, nil)
        end
        if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
            pcall(ItemProperties.InvalidateObjectPropsCache, updateId)
        end
    end

    for id, _ in pairs(ContainerWindow.OpenContainers) do
        if ContainerWindow.RegisteredItems[id] and ContainerWindow.RegisteredItems[id][updateId] then
            if hadSubContCache and not (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[updateId]) then
                ContainerWindow.PendingSubContProps = ContainerWindow.PendingSubContProps or {}
                ContainerWindow.PendingSubContProps[updateId] = {
                    containerId    = id,
                    attempts       = 0,
                    forceRefresh   = true,
                    registeredByUs = true,
                    nextCheckAt    = ((Interface and Interface.TimeSinceLogin) or 0) + 0.12,
                }
            end
            ContainerWindow.UpdateObject("ContainerWindow_" .. id, updateId)
        end
    end

    -- [BUG-562] When bandage/ammo quantity inside a First Aid Belt or Quiver updates, refresh its parent slot & Paperdoll
    local updObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[updateId]
    if updObj and ContainerWindow.KnownSubBagItemMeta and ContainerWindow.KnownSubBagItemMeta[updateId] then
        ContainerWindow.KnownSubBagItemMeta[updateId].quantity = tonumber(updObj.quantity) or 1
    end
    local parentContId = nil
    if ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[updateId] then
        parentContId = tonumber(ContainerWindow.ItemLocationMap[updateId].containerId)
    end
    if (not parentContId or parentContId <= 0) and ContainerWindow.KnownPlayerSubBagItems then
        for subCid, idList in pairs(ContainerWindow.KnownPlayerSubBagItems) do
            if type(idList) == "table" then
                for k = 1, #idList do
                    if tonumber(idList[k]) == updateId then
                        parentContId = tonumber(subCid)
                        break
                    end
                end
            end
            if parentContId and parentContId > 0 then break end
        end
    end
    if parentContId and parentContId > 0 and ContainerWindow.OpenContainers and ContainerWindow.RegisteredItems then
        local pObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[parentContId]
        local pProps = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[parentContId]
        local isSpecialParent = (ItemProperties and ItemProperties.IsFirstAidBeltItem and ItemProperties.IsFirstAidBeltItem(pObj, pProps))
            or (ItemProperties and ItemProperties.IsQuiverItem and ItemProperties.IsQuiverItem(pObj, pProps))
        if isSpecialParent then
            for openCid, _ in pairs(ContainerWindow.OpenContainers) do
                if openCid ~= parentContId and ContainerWindow.RegisteredItems[openCid] and ContainerWindow.RegisteredItems[openCid][parentContId] then
                    ContainerWindow.UpdateObject("ContainerWindow_" .. openCid, parentContId)
                end
            end
            if PaperdollWindow and PaperdollWindow.LastValidSlotMeta and PaperdollWindow.LastValidSlotMeta[parentContId] then
                PaperdollWindow.LastValidSlotMeta[parentContId] = nil
            end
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

    -- Always keep LegacyContainers=true in memory while Artemis is running so C++ maintains freeformcontainer_texture<id>
    -- BUG-552: Do NOT call UserSettingsChanged() here so character XML is never polluted with LegacyContainers=true
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        if not SystemData.Settings.Interface.LegacyContainers then
            SystemData.Settings.Interface.LegacyContainers = true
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
        { str = W("120%"),        flags = 0, returnCode = "bag_scale_120", param = id, pressed = (curPct == 120) },
        { str = W("140%"),        flags = 0, returnCode = "bag_scale_140", param = id, pressed = (curPct == 140) },
        { str = W("160%"),        flags = 0, returnCode = "bag_scale_160", param = id, pressed = (curPct == 160) },
        { str = W("180%"),        flags = 0, returnCode = "bag_scale_180", param = id, pressed = (curPct == 180) },
        { str = W("200%"),        flags = 0, returnCode = "bag_scale_200", param = id, pressed = (curPct == 200) },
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
        if splitEn then
            ContextMenu.CreateLuaContextMenuItemWithString(W("  下段を一番下 (末尾) へ移動"), 0, "split_scroll_bottom", id, false)
            ContextMenu.CreateLuaContextMenuItemWithString(W("  下段を一番上 (先頭) へ移動"), 0, "split_scroll_top", id, false)
        end
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("[位置ロック] ガンプ位置を固定"), 0, "toggle_poslock", id, isPosLocked)
    ContextMenu.CreateLuaContextMenuItemWithString(W("[サイズロック] バッグの枠サイズを固定"), 0, "toggle_sizelock", id, isSizeLocked)
    ContextMenu.CreateLuaContextMenuItemWithString(W("[表示ロック] カバンアート保護ロック"), 0, "toggle_artlock", id, isLocked)
    local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
    local isCorpseCont = (openInfo and openInfo.isCorpse == true)
    local isTransientCont = (not isCorpseCont) and (not isRootBp) and ContainerWindow.IsTransientWorldContainer(id, openInfo)
    if not isRootBp then
        if isCorpseCont then
            ContextMenu.CreateLuaContextMenuItemWithString(W("[位置記憶] この位置を死体の基準位置にする"), 0, "set_base_pos", id, false)
            ContextMenu.CreateLuaContextMenuItemWithString(W("[位置リセット] 死体の基準位置を初期値に戻す"), 0, "reset_bag_pos", id, false)
        elseif isTransientCont then
            ContextMenu.CreateLuaContextMenuItemWithString(W("[位置記憶] この位置を宝箱の基準位置にする"), 0, "set_base_pos", id, false)
            ContextMenu.CreateLuaContextMenuItemWithString(W("[位置リセット] 宝箱の基準位置を初期値に戻す"), 0, "reset_bag_pos", id, false)
        else
            ContextMenu.CreateLuaContextMenuItemWithString(W("[位置リセット] 個別位置を解除して自動配置に戻す"), 0, "reset_bag_pos", id, false)
        end
    end
    local cfMenu = Artemis and Artemis.ContainerFilter
    if cfMenu then
        local fltNow = cfMenu.ShouldFilterContainer and cfMenu.ShouldFilterContainer(id)
        local dimNow = (cfMenu.DimUnmatched == true)
        ContextMenu.CreateLuaContextMenuItemWithString(W("🔍 コンテナ検索..."), 0, "open_container_search", id, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ ルートフィルター設定..."), 0, "open_loot_filter", id, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("[ルート] ルートフィルター適用 (現在:" .. (fltNow and "ON" or "OFF") .. ")"), 0, "toggle_bag_filter_override", id, fltNow == true)
        ContextMenu.CreateLuaContextMenuItemWithString(W("[減光] 条件外アイテムを暗くする"), 0, "toggle_loot_dim", id, dimNow)
    end
    local defModeLbl = isCorpseCont
        and "[既定] このモードを死体コンテナの標準にする"
        or "[既定] このモードを通常袋の標準にする"
    ContextMenu.CreateLuaContextMenuItemWithString(W(defModeLbl), 0, "set_default_bag", id, false)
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
            ContainerWindow.SetBackpackOpenState(false, true)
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
    elseif returnCode == "set_base_pos" then
        ContainerWindow.SaveContainerPosition(id, true)
    elseif returnCode == "reset_bag_pos" then
        ContainerWindow.ResetContainerPosition(id)
    elseif returnCode == "open_container_search" then
        if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OpenForContainer then
            Artemis.ContainerSearch.OpenForContainer(id)
        end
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
        local openInfo = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
        if openInfo and openInfo.isCorpse then
            Artemis.DataStore.SaveString("Artemis_DefaultCorpseMode", cur)
        else
            Artemis.DataStore.SaveString("Artemis_DefaultBagMode", cur)
        end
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
        local nItems = math.max(tonumber(cData.numItems) or 0, #cData.ContainedItems)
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
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if id and id ~= 0 and Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleContainerOverride then
        Artemis.ContainerFilter.ToggleContainerOverride(id)
    end
end

function ContainerWindow.OnFilterCfgRClick()
    if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleWindow then
        Artemis.ContainerFilter.ToggleWindow()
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
        body       = W("左クリック: 条件に一致しないアイテムの減光 (Dim) を 1クリックで ON / OFF 切替\n右クリック: ルートフィルター設定を開く"),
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
    local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
    local titleStr, bodyStr
    if cf and cf.GetSummaryTooltip then
        titleStr, bodyStr = cf.GetSummaryTooltip(id, isEn)
    else
        titleStr = isEn and "Loot Filter" or "ルートフィルター"
        bodyStr  = isEn and "Left-click: Toggle filter for this container\nRight-click: Open Loot Filter Settings" or "左クリック: この袋のフィルター適用を切替\n右クリック: ルートフィルター設定を開く"
    end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W(titleStr),
        body       = W(bodyStr),
    })
end

function ContainerWindow.OnSearchBtnClick()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.ToggleForContainer then
        Artemis.ContainerSearch.ToggleForContainer(id)
    end
end

function ContainerWindow.OnSearchBtnRClick()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local cs = Artemis and Artemis.ContainerSearch
    if not cs then return end
    if cs.HasActiveCriteria and cs.HasActiveCriteria() then
        cs.ClearCriteria()
    elseif cs.OpenForContainer then
        cs.OpenForContainer(id)
    end
end

function ContainerWindow.SearchBtnMouseOver()
    local dialog = WindowUtils.GetActiveDialog()
    local id = WindowGetId(dialog)
    local btn = dialog .. "SearchBtn"
    if DoesWindowNameExist(btn .. "Border") then
        WindowSetTintColor(btn .. "Border", 255, 255, 255)
    end
    local cs = Artemis and Artemis.ContainerSearch
    local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
    local titleStr, bodyStr
    if cs and cs.GetSummaryTooltip then
        titleStr, bodyStr = cs.GetSummaryTooltip(id, isEn)
    else
        titleStr = isEn and "Container Search" or "コンテナ検索"
        bodyStr  = isEn and "Left-click: Open Container Search" or "左クリック: コンテナ検索を開く"
    end
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W(titleStr),
        body       = W(bodyStr),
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
    local Ag = Artemis and Artemis.Agents
    local pIdx = (Ag and Ag.ActiveProfile and Ag.ActiveProfile.res) or 1
    local pObj = Ag and Ag.Profiles and Ag.Profiles.res and Ag.Profiles.res[pIdx]
    local pName = (pObj and pObj.name) or ("補充 #" .. tostring(pIdx))
    local isOwnBag = (Ag and Ag.IsPlayerOwnedContainer and Ag.IsPlayerOwnedContainer(id)) or ContainerWindow.IsPlayerPrimaryBackpack(id)
    local bodyTxt = isOwnBag
        and "左クリック: 指定済みの補充元（または開いている銀行/箱）からこのバッグへ不足分を自動補充します。\n右クリック: 補充プロファイル切替 ／ このバッグを補充先に指定 ／ 中身を記憶 ／ 管理画面を開く"
        or  "左クリック: このコンテナから補充先バッグ（既定: メインカバン）へ、目標個数に対する不足分だけを自動補充します。\n右クリック: 補充プロファイル切替 ／ この箱を補充元に指定 ／ 管理画面を開く"
    ItemProperties.SetActiveItem({
        windowName = SystemData.ActiveWindow.name,
        itemId     = id,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = W(string.format("[補充] ワンクリック差分補充 (%s)", pName)),
        body       = W(bodyTxt),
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
            local g2s = ContainerWindow.GridToSlotMap and ContainerWindow.GridToSlotMap[containerId]
            if g2s then
                local fastIdx = g2s[gridIndex]
                local fastItem = fastIdx and cData.ContainedItems[fastIdx]
                if fastItem and fastItem.gridIndex == gridIndex then
                    return fastIdx
                end
            end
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
            -- Ctrl+Drag picks up 1 item from stack (temporarily bypass holdShiftToUnstack when ON)
            if flags and ButtonFlags and flags == ButtonFlags.CONTROL and GenericQuantity and initQty > 1 then
                GenericQuantity.AutoPickOne = true
                local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
                if go and go.holdShiftToUnstack == true then
                    GenericQuantity._RestoreHoldShift = true
                    go.holdShiftToUnstack = false
                    if UserSettingsChanged then
                        pcall(UserSettingsChanged)
                    end
                end
                DragSlotSetObjectMouseClickData(objectId, SystemData.DragSource.SOURCETYPE_CONTAINER)
            else
                if GenericQuantity and (not DoesWindowNameExist("GenericQuantityWindow")) then
                    GenericQuantity.AutoPickOne = false
                    if GenericQuantity.RestoreHoldShiftIfNeeded then
                        GenericQuantity.RestoreHoldShiftIfNeeded()
                    end
                end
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
            -- [BUG-387] Schedule single delayed OPL re-probe when double-clicking a charged item inside a container
            if ContainerWindow.ScheduleItemChargeReprobe then
                ContainerWindow.ScheduleItemChargeReprobe(objectId, containerId)
            end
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
        if ContainerWindow.SetSubContCountCacheEntry then
            ContainerWindow.SetSubContCountCacheEntry(clickedObjId, nil)
        end
        ContainerWindow.PendingSubContProps = ContainerWindow.PendingSubContProps or {}
        ContainerWindow.PendingSubContProps[clickedObjId] = {
            containerId    = containerId,
            attempts       = 0,
            forceRefresh   = true,
            registeredByUs = true,
            nextCheckAt    = ((Interface and Interface.TimeSinceLogin) or 0) + 0.35,
        }
    end
end

function ContainerWindow.OnContainerRelease()
    if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
        local containerId = WindowGetId(WindowUtils.GetActiveDialog())
        if ContainerWindow.ArtLocks[containerId] then
            return
        end
        -- BUG-480: In 2D_Freeform mode, let C++ handle exact 2D drop coordinates on FreeformView
        if IsFreeformMode(containerId) then
            local overName = SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name
            if overName == ("ContainerWindow_" .. tostring(containerId) .. "FreeformView") then
                return
            end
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

-- BUG-029 / BUG-345 / BUG-353: Container Protection, Vendor Detection & Lightweight Diagnostics
ContainerWindow.ConfirmedWorldChests     = ContainerWindow.ConfirmedWorldChests     or {}
ContainerWindow.LiveContainerOplRegs     = ContainerWindow.LiveContainerOplRegs     or {}
ContainerWindow.RememberedVendorParents  = ContainerWindow.RememberedVendorParents  or {}
ContainerWindow._RememberedVendorOrder   = ContainerWindow._RememberedVendorOrder   or {}
ContainerWindow._LastLootBlockReason     = ContainerWindow._LastLootBlockReason     or {}

local MAX_REMEMBERED_VENDOR_PARENTS = 64

-- Official OSI House Lockdown / Secure OPL TIDs
local HOUSE_PROT_TIDS = {
    [501643]  = true, -- Locked Down
    [501644]  = true, -- Locked down & secure
    [1061637] = true, -- Locked down & secure (variant)
    [1151686] = true, -- House secure container variant
}

-- BUG-322 / BUG-345 / BUG-353: Official OSI Vendor / Price OPL TIDs
-- (1043304..1043307: Price / Not for sale / Vendor pricing variants, 1062468: For sale; 1043303 prompt TID excluded)
local VENDOR_ITEM_TIDS = {
    [1043304] = true,
    [1043305] = true,
    [1043306] = true,
    [1043307] = true,
    [1062468] = true,
}

local function RememberVendorParent(cid)
    local numId = tonumber(cid) or 0
    if numId <= 0 then return end
    ContainerWindow.RememberedVendorParents = ContainerWindow.RememberedVendorParents or {}
    ContainerWindow._RememberedVendorOrder  = ContainerWindow._RememberedVendorOrder  or {}
    if ContainerWindow.RememberedVendorParents[numId] then
        return
    end
    ContainerWindow.RememberedVendorParents[numId] = true
    table.insert(ContainerWindow._RememberedVendorOrder, numId)
    while #ContainerWindow._RememberedVendorOrder > MAX_REMEMBERED_VENDOR_PARENTS do
        local evicted = table.remove(ContainerWindow._RememberedVendorOrder, 1)
        if evicted then
            ContainerWindow.RememberedVendorParents[evicted] = nil
        end
    end
end

local function RecordLootBlockReason(cid, reason)
    local numId = tonumber(cid) or 0
    if numId <= 0 then return end
    ContainerWindow._LastLootBlockReason = ContainerWindow._LastLootBlockReason or {}
    ContainerWindow._LastLootBlockReason[numId] = reason
end

local function ClearConfirmedWorldChestWithDiag(cid, reason)
    local numId = tonumber(cid) or 0
    if numId <= 0 then return end
    RecordLootBlockReason(numId, reason)
    if ContainerWindow.ConfirmedWorldChests and ContainerWindow.ConfirmedWorldChests[numId] == true then
        ContainerWindow.ConfirmedWorldChests[numId] = nil
        if Artemis and Artemis.Log then
            pcall(Artemis.Log, string.format(
                "[ContainerLootDiag] ConfirmedWorldChest revoked: cid=%d reason=%s",
                numId, tostring(reason or "unknown")
            ))
        end
    end
end

local function NormalizeOplLine(raw)
    if not raw or raw == L"" then
        return "", ""
    end
    local val = raw
    if type(val) == "wstring" and WindowUtils and WindowUtils.translateMarkup then
        local okTr, trW = pcall(WindowUtils.translateMarkup, val)
        if okTr and trW ~= nil then
            val = trW
        end
    end
    local s = (Artemis and Artemis.S and Artemis.S(val)) or (WStringToString and WStringToString(val)) or ""
    if s == "" then
        return "", ""
    end
    s = string.match(s, "^%s*(.-)%s*$") or ""
    s = string.gsub(s, "^\227\128\128+", "")
    s = string.gsub(s, "\227\128\128+$", "")
    return s, string.lower(s)
end

local function MatchVendorOplLine(s, low)
    if s == "" then return nil end
    if string.find(s, "^価格%s*[:：]") then return "line:価格" end
    if string.find(s, "^値段%s*[:：]") then return "line:値段" end
    if string.find(s, "^非売品") then return "line:非売品" end
    if string.find(low, "^price%s*:") then return "line:price" end
    if string.find(low, "^not for sale") then return "line:not_for_sale" end
    if string.find(low, "^for sale") then return "line:for_sale" end
    return nil
end

local function IsConfirmedGroundWorldChest(numId)
    if not numId or numId <= 0 then
        return false
    end
    if not (ContainerWindow.ConfirmedWorldChests and ContainerWindow.ConfirmedWorldChests[numId] == true) then
        return false
    end
    if ContainerWindow.VendorContainers and ContainerWindow.VendorContainers[numId] == true then
        return false
    end
    local pId = ContainerWindow.ResolveParentContainerId and ContainerWindow.ResolveParentContainerId(numId) or 0
    return (pId == 0)
end

-- BUG-029 / BUG-353: Inspect a single container's OPL for house lockdown/secure/vendor/bank protection
-- Returns: isProtected (bool), hasOplData (bool), isDragonNest (bool), hitReason (string|nil)
function ContainerWindow.CheckSingleContainerOplProtection(cid)
    local numId = tonumber(cid) or 0
    if numId <= 0 then
        return false, false, false, nil
    end

    local tids = nil
    local propList = nil

    if ItemProperties and ItemProperties.GetObjectPropertiesArray then
        local okA, arr = pcall(ItemProperties.GetObjectPropertiesArray, numId, "ContainerWindow_ProtCheck")
        if okA and type(arr) == "table" then
            tids = arr.PropertiesTids
            propList = arr.PropertiesList
        end
    end
    if (not tids or #tids == 0) and (not propList or #propList == 0) then
        local ip = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[numId]
        if ip then
            tids = ip.PropertiesTids
            propList = ip.PropertiesList
        end
    end

    local hasOpl = false
    local isDragonNest = false

    if type(tids) == "table" and #tids > 0 then
        hasOpl = true
        for i = 1, #tids do
            local tid = tonumber(tids[i]) or 0
            if HOUSE_PROT_TIDS[tid] then
                return true, true, false, "tid:" .. tostring(tid)
            end
            if VENDOR_ITEM_TIDS[tid] then
                return true, true, false, "vendor_tid:" .. tostring(tid)
            end
            -- 1164840 = Dragon's Nest
            if tid == 1164840 then
                isDragonNest = true
            end
        end
    end

    if type(propList) == "table" and #propList > 0 then
        hasOpl = true
        for i = 1, #propList do
            local s, low = NormalizeOplLine(propList[i])
            if s ~= "" then
                local vHit = MatchVendorOplLine(s, low)
                if vHit then
                    return true, true, false, "vendor_" .. vHit
                end
                if string.find(s, "ロックダウン", 1, true)
                    or string.find(s, "セキュア", 1, true)
                    or string.find(low, "locked down", 1, true)
                    or string.find(low, "%f[%a]secure%f[%A]")
                    or string.find(low, "vendor", 1, true)
                    or string.find(s, "ベンダー", 1, true)
                    or string.find(low, "bank box", 1, true)
                    or string.find(s, "銀行", 1, true)
                    or string.find(s, "貸金庫", 1, true)
                then
                    return true, true, false, "line:" .. s
                end
                if string.find(s, "竜の巣", 1, true)
                    or string.find(low, "dragon nest", 1, true)
                    or string.find(low, "dragon's nest", 1, true)
                then
                    isDragonNest = true
                end
            end
        end
    end

    return false, hasOpl, isDragonNest, nil
end

-- BUG-029 / BUG-345 / BUG-353: Check container AND its parent container hierarchy (up to 6 levels) for secure/lockdown/bank/backpack/mobile protection
-- Returns: isProtected (bool), hasOplData (bool), isDragonNest (bool)
function ContainerWindow.IsContainerSecuredOrProtected(id)
    local numId = tonumber(id) or 0
    if numId <= 0 then
        return true, false, false
    end

    if IsMobile then
        local okM, isMob = pcall(IsMobile, numId)
        if okM and isMob == true then
            ClearConfirmedWorldChestWithDiag(numId, "mobile_self")
            return true, true, false
        end
    end

    -- [BUG-612] Player Bank Box & nested bank containers are always protected (Metal Chest OPL has no "Bank" text)
    if ContainerWindow.IsPlayerBankContainer(numId) or ContainerWindow.IsInPlayerBankHierarchy(numId) then
        ClearConfirmedWorldChestWithDiag(numId, "prot_bank")
        return true, true, false
    end

    local selfProt, selfHasOpl, selfNest, selfHit = ContainerWindow.CheckSingleContainerOplProtection(numId)
    if selfProt then
        ClearConfirmedWorldChestWithDiag(numId, "prot_self:" .. tostring(selfHit or "opl"))
        return true, true, false
    end

    -- Walk parent hierarchy (catches pouches/boxes inside house secure chests, bank boxes, or backpacks)
    local cur = numId
    local allOplReady = selfHasOpl
    for _ = 1, 6 do
        local pId = ContainerWindow.ResolveParentContainerId and ContainerWindow.ResolveParentContainerId(cur) or 0
        if not pId or pId == 0 or pId == cur then
            break
        end
        if ContainerWindow.IsPlayerBankContainer(pId) then
            ClearConfirmedWorldChestWithDiag(numId, "prot_parent_bank:" .. tostring(pId))
            return true, true, false
        end
        if ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(pId) then
            ClearConfirmedWorldChestWithDiag(numId, "prot_parent_bp:" .. tostring(pId))
            return true, true, false
        end
        if IsInPlayerBackPack then
            local okP, pInBp = pcall(IsInPlayerBackPack, pId)
            if okP and pInBp == true then
                ClearConfirmedWorldChestWithDiag(numId, "prot_parent_inbp:" .. tostring(pId))
                return true, true, false
            end
        end
        if IsMobile then
            local okPm, pIsMob = pcall(IsMobile, pId)
            if okPm and pIsMob == true then
                ClearConfirmedWorldChestWithDiag(numId, "prot_parent_mobile:" .. tostring(pId))
                return true, true, false
            end
        end
        local pProt, pHasOpl, pNest, pHit = ContainerWindow.CheckSingleContainerOplProtection(pId)
        if pProt then
            ClearConfirmedWorldChestWithDiag(numId, "prot_parent:" .. tostring(pId) .. ":" .. tostring(pHit or "opl"))
            return true, true, false
        end
        if not pHasOpl then
            -- Parent OPL not yet loaded -> fail-safe to prevent looting from pouch inside unloaded secure chest
            allOplReady = false
        end
        if pNest then
            selfNest = true
        end
        cur = pId
    end

    local isVendorCached = (ContainerWindow.VendorContainers and ContainerWindow.VendorContainers[numId] == true)
    if isVendorCached then
        ClearConfirmedWorldChestWithDiag(numId, "vendor_cached")
        return false, allOplReady, selfNest
    end

    -- BUG-345: Remember verified open non-protected world chests (DH / T-Map / Dragon Nest)
    -- so transient OPL refreshes after looting item #1 never drop LootAll or block item #2+.
    if allOplReady or selfNest then
        if ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId] ~= nil then
            ContainerWindow.ConfirmedWorldChests = ContainerWindow.ConfirmedWorldChests or {}
            ContainerWindow.ConfirmedWorldChests[numId] = true
        end
        if ContainerWindow._LastLootBlockReason then
            ContainerWindow._LastLootBlockReason[numId] = nil
        end
        return false, true, selfNest
    elseif ContainerWindow.ConfirmedWorldChests and ContainerWindow.ConfirmedWorldChests[numId] == true then
        return false, true, selfNest
    end

    RecordLootBlockReason(numId, "no_opl")
    return false, allOplReady, selfNest
end

-- BUG-322 / BUG-353 Layer 1: Check whether an individual item's OPL carries player-vendor price / sale markers
-- Returns: isVendor (bool), hitReason (string|nil)
function ContainerWindow.IsVendorItemOpl(objectId, allowQuery)
    local oid = tonumber(objectId) or 0
    if oid <= 0 then return false, nil end

    local tids = nil
    local propList = nil

    -- 1. Live WindowData.ItemProperties[oid] (object-bound, zero cost)
    local live = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
    if live and ((type(live.PropertiesTids) == "table" and #live.PropertiesTids > 0) or (type(live.PropertiesList) == "table" and #live.PropertiesList > 0)) then
        tids = live.PropertiesTids
        propList = live.PropertiesList
    end

    -- 2. Cached snapshot in ItemProperties.CachedObjectProps[oid] (object-bound, zero cost)
    if not tids and not propList and ItemProperties and ItemProperties.CachedObjectProps then
        local cached = ItemProperties.CachedObjectProps[oid]
        local inner = (type(cached) == "table" and type(cached.data) == "table") and cached.data or cached
        if type(inner) == "table" and ((type(inner.PropertiesTids) == "table" and #inner.PropertiesTids > 0) or (type(inner.PropertiesList) == "table" and #inner.PropertiesList > 0)) then
            tids = inner.PropertiesTids
            propList = inner.PropertiesList
        end
    end

    -- 3. Optional full query (only for explicit user right-click target, never during sample scans)
    -- NOTE (BUG-353): Shared hover buffer WindowData.ItemProperties[0] is intentionally NOT read here
    -- because CurrentHover updates synchronously before C++ refreshes slot [0], risking stale OPL cross-contamination.
    if allowQuery and not tids and not propList and ItemProperties and ItemProperties.GetObjectPropertiesArray then
        local okA, arr = pcall(ItemProperties.GetObjectPropertiesArray, oid, "ContainerWindow_VendorCheck")
        if okA and type(arr) == "table" then
            tids = arr.PropertiesTids
            propList = arr.PropertiesList
        end
    end

    if type(tids) == "table" then
        for i = 1, #tids do
            local tid = tonumber(tids[i]) or 0
            if VENDOR_ITEM_TIDS[tid] then
                return true, "tid:" .. tostring(tid)
            end
        end
    end

    if type(propList) == "table" then
        for i = 1, #propList do
            local s, low = NormalizeOplLine(propList[i])
            local hit = MatchVendorOplLine(s, low)
            if hit then
                return true, hit
            end
        end
    end

    return false, nil
end

local function IsNonCorpseBackpackName(cData)
    local cNameW = cData and cData.containerName
    if not cNameW or cNameW == L"" then return false end
    local s = (Artemis and Artemis.S and Artemis.S(cNameW)) or (WStringToString and WStringToString(cNameW)) or ""
    if s == "" then return false end
    local low = string.lower(s)
    if string.find(s, "バックパック", 1, true)
        or string.find(low, "backpack", 1, true)
        or string.find(low, "vendor", 1, true)
        or string.find(s, "ベンダー", 1, true)
    then
        return true
    end
    return false
end

-- BUG-322 Layer 2: Multi-layer detection for Player Vendor / Mobile-owned containers (root backpack & nested sub-bags)
function ContainerWindow.IsVendorOrMobileContainer(containerId, cData)
    local numId = tonumber(containerId) or 0
    if numId <= 0 then return false end

    -- Never misclassify player's own backpack hierarchy, bank box, or corpses
    if ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(numId) then
        return false
    end
    if ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(numId) then
        return false
    end
    if ContainerWindow.IsInPlayerBankHierarchy and ContainerWindow.IsInPlayerBankHierarchy(numId) then
        return false
    end
    local cd = cData or (WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[numId])
    local isCorpse = (cd and cd.isCorpse == true)
        or (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId] and ContainerWindow.OpenContainers[numId].isCorpse == true)
    if isCorpse then
        return false
    end

    if ContainerWindow.VendorContainers and ContainerWindow.VendorContainers[numId] then
        return true
    end

    -- [BUG-404] Passive zero-packet check: detect whether container or ancestor is PlayerBank or a House Secure/Lockdown container
    local function IsHouseSecureOrBankCached(cid)
        if not cid or cid <= 0 then return false end
        if ContainerWindow.IsPlayerBankContainer(cid) then
            return true
        end
        local tids, propList
        local live = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[cid]
        if live and ((type(live.PropertiesTids) == "table" and #live.PropertiesTids > 0) or (type(live.PropertiesList) == "table" and #live.PropertiesList > 0)) then
            tids = live.PropertiesTids
            propList = live.PropertiesList
        elseif ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[cid] then
            local ce = ItemProperties.CachedObjectProps[cid]
            local inner = (type(ce) == "table" and type(ce.data) == "table") and ce.data or ce
            if type(inner) == "table" then
                tids = inner.PropertiesTids
                propList = inner.PropertiesList
            end
        end
        local hitHouse = false
        if type(tids) == "table" then
            for i = 1, #tids do
                local tid = tonumber(tids[i]) or 0
                if VENDOR_ITEM_TIDS[tid] then return false end
                if HOUSE_PROT_TIDS[tid] then hitHouse = true end
            end
        end
        if type(propList) == "table" then
            for i = 1, #propList do
                local s, low = NormalizeOplLine(propList[i])
                if MatchVendorOplLine(s, low) then return false end
                if string.find(s, "ロックダウン", 1, true)
                    or string.find(s, "セキュア", 1, true)
                    or string.find(low, "locked down", 1, true)
                    or string.find(low, "%f[%a]secure%f[%A]")
                    or string.find(low, "bank box", 1, true)
                    or string.find(s, "銀行", 1, true)
                    or string.find(s, "貸金庫", 1, true)
                then
                    hitHouse = true
                end
            end
        end
        return hitHouse
    end

    if IsHouseSecureOrBankCached(numId) then
        return false
    end
    do
        local walkCur = numId
        for _ = 1, 6 do
            local pId = ContainerWindow.ResolveParentContainerId and ContainerWindow.ResolveParentContainerId(walkCur) or 0
            if not pId or pId == 0 or pId == walkCur then break end
            if (ContainerWindow.VendorContainers and ContainerWindow.VendorContainers[pId])
                or (ContainerWindow.RememberedVendorParents and ContainerWindow.RememberedVendorParents[pId])
            then
                break
            end
            if IsMobile then
                local okM, isMob = pcall(IsMobile, pId)
                if okM and isMob == true then break end
            end
            if IsHouseSecureOrBankCached(pId)
                or (ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(pId))
            then
                return false
            end
            walkCur = pId
        end
    end

    local function markVendor(reason)
        ContainerWindow.VendorContainers = ContainerWindow.VendorContainers or {}
        ContainerWindow.VendorContainers[numId] = true
        RememberVendorParent(numId)
        ClearConfirmedWorldChestWithDiag(numId, reason or "vendor")
        return true
    end

    -- Layer 2a: Matches any open Mobile Paperdoll's backpackId (vendor / other PC / pet)
    if WindowData and type(WindowData.Paperdoll) == "table" then
        for mobId, pd in pairs(WindowData.Paperdoll) do
            if type(pd) == "table" and tonumber(pd.backpackId) == numId then
                local selfMobId = WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
                if tonumber(mobId) ~= selfMobId then
                    return markVendor("vendor_2a")
                end
            end
        end
    end

    -- Layer 2b: Non-corpse container named "バックパック" / "backpack" / "vendor" / "ベンダー"
    -- (Player's own backpack was already excluded above; world treasure chests / DH chests / Dragon's Nests are never named Backpack)
    if IsNonCorpseBackpackName(cd) then
        return markVendor("vendor_2b")
    end

    -- Layer 2c: Walk parent container hierarchy (up to 6 levels) for Mobile owner, cached/remembered vendor parent, or non-corpse Backpack parent
    local cur = numId
    for _ = 1, 6 do
        local pId = ContainerWindow.ResolveParentContainerId and ContainerWindow.ResolveParentContainerId(cur) or 0
        if not pId or pId == 0 or pId == cur then
            break
        end
        if (ContainerWindow.VendorContainers and ContainerWindow.VendorContainers[pId])
            or (ContainerWindow.RememberedVendorParents and ContainerWindow.RememberedVendorParents[pId])
        then
            return markVendor("vendor_2c:pId=" .. tostring(pId))
        end
        if IsMobile then
            local okM, isMob = pcall(IsMobile, pId)
            if okM and isMob == true then
                return markVendor("vendor_2c:mobile_pId=" .. tostring(pId))
            end
        end
        local pData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[pId]
        if pData and not pData.isCorpse and IsNonCorpseBackpackName(pData) then
            return markVendor("vendor_2c:bp_pId=" .. tostring(pId))
        end
        cur = pId
    end

    -- Layer 2d: Sample up to first 8 items using already-cached OPL (zero extra network requests)
    -- BUG-353: Never let a single item OPL false-positive revoke an already-verified ground world chest (pId == 0)
    if (not IsConfirmedGroundWorldChest(numId)) and cd and type(cd.ContainedItems) == "table" then
        local maxK = math.min(8, math.max(tonumber(cd.numItems) or 0, #cd.ContainedItems))
        for k = 1, maxK do
            local ent = cd.ContainedItems[k]
            local oid = ent and tonumber(ent.objectId) or 0
            if oid > 0 then
                local isV, hitReason = ContainerWindow.IsVendorItemOpl(oid, false)
                if isV then
                    return markVendor("vendor_2d:oid=" .. tostring(oid) .. ":" .. tostring(hitReason or "opl"))
                end
            end
        end
    end

    return false
end

-- BUG-029: Decide whether right-clicking an item in containerId should perform fast loot
function ContainerWindow.IsEligibleForRightClickLoot(containerId, cData)
    local numId = tonumber(containerId) or 0
    if numId <= 0 then return false end
    if ContainerWindow.ArtLocks and ContainerWindow.ArtLocks[numId] then return false end
    if ContainerWindow.IsInPlayerBackpackHierarchy(numId) then return false end
    if ContainerWindow.IsInPlayerBankHierarchy(numId) then return false end

    local isCorpse = (cData and cData.isCorpse == true)
        or (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[numId] and ContainerWindow.OpenContainers[numId].isCorpse == true)
    if isCorpse then
        return true
    end

    -- BUG-322: Never allow fast right-click loot inside player vendor or mobile-owned containers
    if ContainerWindow.IsVendorOrMobileContainer(numId, cData) then
        return false
    end

    local enabled = true
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        enabled = (Artemis.Settings.Get("Container", "WorldChestRightClickLoot", true) == true)
    elseif ContainerWindow.EnableWorldChestRightClickLoot == false then
        enabled = false
    end
    if not enabled then
        return false
    end

    -- Extra name-based safeguard for bank / vendor containers
    local cNameW = cData and cData.containerName
    if cNameW and cNameW ~= L"" then
        local cNameS = (Artemis and Artemis.S and Artemis.S(cNameW)) or WStringToString(cNameW) or ""
        local cNameLow = string.lower(cNameS)
        if string.find(cNameLow, "bank box", 1, true)
            or string.find(cNameS, "銀行", 1, true)
            or string.find(cNameS, "貸金庫", 1, true)
            or string.find(cNameLow, "vendor", 1, true)
            or string.find(cNameS, "ベンダー", 1, true)
        then
            return false
        end
    end

    local isProtected, hasOpl, isDragonNest = ContainerWindow.IsContainerSecuredOrProtected(numId)
    if isProtected then
        return false
    end
    if isDragonNest then
        return true
    end
    -- Fail-safe: require OPL to be loaded before allowing world-chest right-click loot
    if not hasOpl then
        return false
    end

    return true
end

ContainerWindow._RBtnSuppressClose = ContainerWindow._RBtnSuppressClose or {}

function ContainerWindow.OnItemGet(flags)
    local index = WindowGetId(SystemData.ActiveWindow.name)
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, index)
    local cData = WindowData.ContainerWindow[containerId]

    local objectId = (slotNum and cData and cData.ContainedItems and cData.ContainedItems[slotNum]) and cData.ContainedItems[slotNum].objectId or 0
    if not objectId or objectId == 0 then
        -- Empty slot pressed: clear suppressUp (keep fastLootGraceUntil to prevent rapid-loot misclose)
        if containerId and ContainerWindow._RBtnSuppressClose[containerId] then
            ContainerWindow._RBtnSuppressClose[containerId].suppressUp = false
        end
        return
    end

    -- BUG-034: Mark that RButtonDown landed on an item so the matching RButtonUp never closes the container
    local now = (Interface and Interface.TimeSinceLogin) or 0
    local sup = ContainerWindow._RBtnSuppressClose[containerId] or {}
    sup.suppressUp = true
    ContainerWindow._RBtnSuppressClose[containerId] = sup

    -- [BUG-061] Alt + Right-click opens instant ContainerFilter learning mini-menu (zero conflict with Fast Loot / Shift+Right)
    local fNum = tonumber(flags) or 0
    local isAlt = false
    local altBit = (ButtonFlags and tonumber(ButtonFlags.ALT)) or (SystemData and SystemData.ButtonFlags and tonumber(SystemData.ButtonFlags.ALT)) or 16
    if altBit > 0 and fNum > 0 then
        isAlt = (fNum == altBit) or (math.floor(fNum / altBit) % 2 == 1)
    end
    if isAlt and Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.OpenQuickLearnMenu then
        local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
        Artemis.ContainerFilter.OpenQuickLearnMenu(containerId, objectId, oInfo and oInfo.name or "")
        return
    end

    -- Shift + Right-click always opens normal context menu even in corpses / treasure chests
    local isShift = false
    if flags and ButtonFlags and ButtonFlags.SHIFT then
        local sBit = tonumber(ButtonFlags.SHIFT) or 4
        isShift = (fNum == sBit) or (math.floor(fNum / sBit) % 2 == 1)
    end

    -- BUG-322 / BUG-353: Instant per-item vendor OPL guard (skipped for already-verified ground world chests)
    if not IsConfirmedGroundWorldChest(containerId) then
        local isVendorItem, hitReason = false, nil
        if ContainerWindow.IsVendorItemOpl then
            isVendorItem, hitReason = ContainerWindow.IsVendorItemOpl(objectId, true)
        end
        if isVendorItem then
            ContainerWindow.VendorContainers = ContainerWindow.VendorContainers or {}
            if containerId and containerId > 0 then
                local wasVendor = (ContainerWindow.VendorContainers[containerId] == true)
                ContainerWindow.VendorContainers[containerId] = true
                RememberVendorParent(containerId)
                ClearConfirmedWorldChestWithDiag(containerId, "item_click:oid=" .. tostring(objectId) .. ":" .. tostring(hitReason or "opl"))
                if not wasVendor and ContainerWindow.RefreshContainerFilterVisuals then
                    pcall(ContainerWindow.RefreshContainerFilterVisuals, containerId)
                end
            end
            RequestContextMenu(objectId)
            return
        end
    end

    -- Fast Right-Click Loot on Corpses & Non-Protected World Chests (DH / T-Map / Dragon Nest) via ActionGate!
    if not isShift and ContainerWindow.IsEligibleForRightClickLoot(containerId, cData) then
        sup.fastLootGraceUntil = now + 0.35
        local itemInfo = WindowData.ObjectInfo[objectId]
        local destBag = ContainerWindow.ResolveLootDestination(itemInfo and itemInfo.objectType, containerId)
        local qty = (itemInfo and itemInfo.quantity and itemInfo.quantity > 0) and itemInfo.quantity or 1

        if Artemis.RareDropAlert and Artemis.RareDropAlert.MarkSelfMoved then
            pcall(Artemis.RareDropAlert.MarkSelfMoved, objectId)
        end
        if Artemis.ActionGate and Artemis.ActionGate.Enqueue then
            -- BUG-302 / BUG-461: Use manualLoot with immediateIfIdle so 1st right-click dispatches in 0ms;
            -- skip already-looted / moved-away items so retries never waste NextActionTime.
            Artemis.ActionGate.Enqueue("manualLoot", "LootItem_" .. tostring(objectId), function()
                if DoesPlayerHaveItem and DoesPlayerHaveItem(objectId) == true then
                    return false
                end
                local curInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
                if curInfo then
                    local curCont = tonumber(curInfo.containerId) or 0
                    if (destBag and destBag ~= 0 and curCont == destBag)
                        or (containerId and containerId ~= 0 and curCont ~= 0 and curCont ~= containerId) then
                        return false
                    end
                end
                if destBag and destBag ~= 0 then
                    MoveItemToContainer(objectId, qty, destBag)
                else
                    DragSlotAutoPickupObject(objectId)
                end
            end, { priority = "high", immediateIfIdle = true })
        else
            DragSlotAutoPickupObject(objectId)
        end
    else
        RequestContextMenu(objectId)
    end
end

function ContainerWindow.OnItemRButtonUp(flags)
    local index = WindowGetId(SystemData.ActiveWindow.name)
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 then return end

    local slotNum = ContainerWindow.GetSlotNumFromGridIndex(containerId, index)
    local cData = WindowData.ContainerWindow[containerId]
    local objectId = (slotNum and cData and cData.ContainedItems and cData.ContainedItems[slotNum]) and cData.ContainedItems[slotNum].objectId or 0

    -- Right-clicking an empty grid slot closes the container (Shift + Right-click opens the settings menu)
    if not objectId or objectId == 0 then
        if flags and ButtonFlags and flags == ButtonFlags.SHIFT then
            ContainerWindow.OpenViewContextMenu(containerId)
        else
            -- BUG-034: Suppress accidental close right after fast right-click loot empties the slot
            local sup = ContainerWindow._RBtnSuppressClose and ContainerWindow._RBtnSuppressClose[containerId]
            if sup then
                local now = (Interface and Interface.TimeSinceLogin) or 0
                if sup.suppressUp then
                    sup.suppressUp = false
                    return
                end
                if (sup.fastLootGraceUntil or 0) >= now then
                    return
                end
            end
            ContainerWindow.CloseContainerById(containerId, dialog)
        end
    elseif ContainerWindow._RBtnSuppressClose and ContainerWindow._RBtnSuppressClose[containerId] then
        ContainerWindow._RBtnSuppressClose[containerId].suppressUp = false
    end
end

-- [BUG-563] Official Default UI compatible Loot Bag destination resolver (Interface.LootBoxID / Action 5740)
-- Gold (3821) always routes to main backpack; missing/banked/self-referential LootBoxID falls back safely to backpack.
function ContainerWindow.ResolveLootDestination(objType, sourceContainerId, opts)
    local bpId = tonumber(opts and opts.backpackId) or tonumber(ContainerWindow.PlayerBackpack) or 0
    if bpId <= 0 and WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        local bp = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if bp and bp.objectId and bp.objectId ~= 0 then
            bpId = tonumber(bp.objectId) or 0
            if not (opts and opts.backpackId) then
                ContainerWindow.PlayerBackpack = bpId
            end
        end
    end

    -- Official Default UI compatibility: Gold (3821) always goes into the main backpack
    if tonumber(objType) == 3821 then
        return bpId
    end

    local lootId = tonumber((opts and opts.lootBoxId ~= nil) and opts.lootBoxId or (Interface and Interface.LootBoxID)) or 0
    local srcId  = tonumber(sourceContainerId) or 0
    if lootId <= 0 or lootId == bpId or (srcId > 0 and lootId == srcId) then
        return bpId
    end

    -- Verify LootBoxID is actually owned inside the player's backpack hierarchy (banked/lost/other-char -> safe fallback)
    local isOwned = false
    if opts and opts.hasItemFn then
        isOwned = (opts.hasItemFn(lootId) == true)
    else
        if DoesPlayerHaveItem and DoesPlayerHaveItem(lootId) == true then
            isOwned = true
        elseif ContainerWindow.IsInPlayerBackpackHierarchy and ContainerWindow.IsInPlayerBackpackHierarchy(lootId) == true then
            isOwned = true
        elseif ContainerWindow.KnownBackpackDirectChildren and ContainerWindow.KnownBackpackDirectChildren[lootId] == true then
            isOwned = true
        elseif ContainerWindow.KnownPlayerSubBagItems then
            for _, idList in pairs(ContainerWindow.KnownPlayerSubBagItems) do
                if type(idList) == "table" then
                    for k = 1, #idList do
                        if tonumber(idList[k]) == lootId then
                            isOwned = true
                            break
                        end
                    end
                end
                if isOwned then break end
            end
        end
    end

    if isOwned then
        return lootId
    end
    return bpId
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

    for i = 1, cData.numItems do
        local entry = cData.ContainedItems[i]
        local objId = entry and entry.objectId or 0
        if objId ~= 0 and Artemis.ActionGate and Artemis.ActionGate.Enqueue then
            local itemInfo = WindowData.ObjectInfo[objId]
            local qty = (itemInfo and itemInfo.quantity and itemInfo.quantity > 0) and itemInfo.quantity or 1
            local destBag = ContainerWindow.ResolveLootDestination(itemInfo and itemInfo.objectType, containerId)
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
    local isOwnBag = (Ag.IsPlayerOwnedContainer and Ag.IsPlayerOwnedContainer(containerId)) or ContainerWindow.IsPlayerPrimaryBackpack(containerId)
    ContextMenu.CreateLuaContextMenuItemWithString(W("★ このコンテナを現在の整理プロファイルの収納先に指定"), 0, "cw_ag_set_dest", containerId, false)
    if isOwnBag then
        ContextMenu.CreateLuaContextMenuItemWithString(W("▶ このバッグへ差分補充 [Restock] を実行"), 0, "cw_ag_run_res", containerId, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ このバッグを現在の補充プロファイルの「補充先」に指定"), 0, "cw_ag_set_res_dest", containerId, false)
    else
        ContextMenu.CreateLuaContextMenuItemWithString(W("▶ このコンテナから差分補充 [Restock] を実行"), 0, "cw_ag_run_res", containerId, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ このコンテナを現在の補充プロファイルの「補充元」に指定"), 0, "cw_ag_set_src", containerId, false)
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
            if Ag.RunRestockFromContainerButton then
                Ag.RunRestockFromContainerButton(containerId, nil)
            else
                Ag.RunRestock(containerId, nil)
            end
        elseif code == "cw_ag_set_res_dest" then
            local prof = Ag.Profiles and Ag.Profiles.res and Ag.Profiles.res[Ag.ActiveProfile.res or 1]
            if prof then
                prof.destBagId = ContainerWindow.IsPlayerPrimaryBackpack(containerId) and 0 or containerId
                Ag.SaveProfile("res", Ag.ActiveProfile.res or 1)
                if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then Ag.RefreshUI() end
            end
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
    if Artemis and Artemis.Agents then
        if Artemis.Agents.RunRestockFromContainerButton then
            Artemis.Agents.RunRestockFromContainerButton(containerId, nil)
        elseif Artemis.Agents.RunRestock then
            Artemis.Agents.RunRestock(containerId, nil)
        end
    end
end

function ContainerWindow.AgentRestockRClick()
    local dialog = WindowUtils.GetActiveDialog()
    local containerId = WindowGetId(dialog)
    if not containerId or containerId == 0 or not ContextMenu or not Artemis or not Artemis.Agents then return end

    local Ag = Artemis.Agents
    local isOwnBag = (Ag.IsPlayerOwnedContainer and Ag.IsPlayerOwnedContainer(containerId)) or ContainerWindow.IsPlayerPrimaryBackpack(containerId)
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
    if isOwnBag then
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ このバッグを現在の補充プロファイルの「補充先」に指定"), 0, "cw_ag_res_dest", containerId, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ このバッグの中身を補充目標として丸ごと記憶"), 0, "cw_ag_res_snap", containerId, false)
    else
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ このコンテナを現在の補充プロファイルの「補充元」に指定"), 0, "cw_ag_res_src", containerId, false)
        ContextMenu.CreateLuaContextMenuItemWithString(W("★ 今の補充先バッグの中身を補充目標として丸ごと記憶"), 0, "cw_ag_res_snap", 0, false)
    end
    ContextMenu.CreateLuaContextMenuItemWithString(W("◆ エージェント統合管理 (補充タブ) を開く"), 0, "cw_ag_res_open", containerId, false)

    ContextMenu.ActivateLuaContextMenu(function(code, param)
        if type(code) == "string" and string.find(code, "^cw_ag_res_run_") and param then
            Ag.ActiveProfile.res = param.p
            Ag.SaveActiveProfileIndex("res")
            if Ag.RunRestockFromContainerButton then
                Ag.RunRestockFromContainerButton(param.cid, param.p)
            else
                Ag.RunRestock(param.cid, param.p)
            end
        elseif code == "cw_ag_res_dest" then
            local prof = Ag.Profiles and Ag.Profiles.res and Ag.Profiles.res[Ag.ActiveProfile.res or 1]
            if prof then
                prof.destBagId = ContainerWindow.IsPlayerPrimaryBackpack(containerId) and 0 or containerId
                Ag.SaveProfile("res", Ag.ActiveProfile.res or 1)
                if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then Ag.RefreshUI() end
            end
        elseif code == "cw_ag_res_src" then
            local prof = Ag.Profiles and Ag.Profiles.res and Ag.Profiles.res[Ag.ActiveProfile.res or 1]
            if prof then
                prof.bagId = containerId
                Ag.SaveProfile("res", Ag.ActiveProfile.res or 1)
                if DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then Ag.RefreshUI() end
            end
        elseif code == "cw_ag_res_snap" then
            Ag.SnapshotBackpackForRestock((tonumber(param) and tonumber(param) > 0) and tonumber(param) or nil)
        elseif code == "cw_ag_res_open" then
            Ag.OpenTab("restock")
        end
    end)
end

function ContainerWindow.CloseContainerById(id, dialogOpt)
    id = tonumber(id) or 0
    local dialog = dialogOpt
    if (not dialog or dialog == "") and id ~= 0 then
        dialog = "ContainerWindow_" .. tostring(id)
    end
    if not dialog or not DoesWindowNameExist(dialog) then
        return
    end
    if id == 0 then
        id = tonumber(WindowGetId(dialog)) or 0
    end
    if id ~= 0 and Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.ClearHighlightsForContainer then
        pcall(Artemis.RareDropAlert.ClearHighlightsForContainer, id)
    end
    if id ~= 0 and ContainerWindow._RBtnSuppressClose then
        ContainerWindow._RBtnSuppressClose[id] = nil
    end
    if id ~= 0 and ContainerWindow.VendorContainers then
        ContainerWindow.VendorContainers[id] = nil
    end
    if id ~= 0 and ContainerWindow.ConfirmedWorldChests then
        ContainerWindow.ConfirmedWorldChests[id] = nil
    end
    if id ~= 0 and ContainerWindow._LastLootBlockReason then
        ContainerWindow._LastLootBlockReason[id] = nil
    end
    if id ~= 0 and ContainerWindow.LiveContainerOplRegs and ContainerWindow.LiveContainerOplRegs[id] then
        ContainerWindow.LiveContainerOplRegs[id] = nil
        if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[id] and WindowData.ItemProperties.CurrentHover ~= id then
            local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(id))
            if not isPinned and UnregisterWindowData then
                pcall(UnregisterWindowData, WindowData.ItemProperties.Type, id)
            end
        end
    end
    if id ~= 0 and ContainerWindow.PendingProtOplWatch then
        ContainerWindow.PendingProtOplWatch[id] = nil
    end
    if id ~= 0 and ContainerWindow.IsPlayerPrimaryBackpack(id) then
        if ContainerWindow.PendingReopen then
            ContainerWindow.PendingReopen[id] = nil
        end
        ContainerWindow.SetBackpackOpenState(false, true)
    end
    DestroyWindow(dialog)
end

function ContainerWindow.OnCloseButton()
    local dialog = WindowUtils.GetActiveDialog()
    local id = dialog and WindowGetId(dialog) or 0
    ContainerWindow.CloseContainerById(id, dialog)
end

function ContainerWindow.OnRightClickWindow(flags)
    -- Right-clicking Header Row 1 (y < 38) or container body/background closes the container.
    -- Right-clicking Header Row 2 empty space (38 <= y <= 66) or Shift+Right-click opens the Container Settings Menu.
    local dialog = WindowUtils.GetActiveDialog()
    local id = dialog and WindowGetId(dialog) or 0
    if id and id ~= 0 then
        if flags and ButtonFlags and flags == ButtonFlags.SHIFT then
            ContainerWindow.OpenViewContextMenu(id)
        else
            -- BUG-067: Header Row 2 (between icon groups, below y=38 divider) opens Container Settings Menu
            local hdrWin = dialog .. "HeaderBar"
            if DoesWindowNameExist(hdrWin) and WindowGetShowing(hdrWin) then
                local _, hy = WindowGetScreenPosition(hdrWin)
                local my = SystemData and SystemData.MousePosition and SystemData.MousePosition.y
                if hy and my then
                    local scale = tonumber(WindowGetScale(dialog)) or 1.0
                    if scale <= 0.05 then scale = 1.0 end
                    local localY = (my - hy) / scale
                    if localY >= 38 and localY <= 66 then
                        ContainerWindow.OpenViewContextMenu(id)
                        return
                    end
                end
            end
            -- BUG-034: Also suppress background right-click close right after fast loot (e.g. ListView row vanished)
            local sup = ContainerWindow._RBtnSuppressClose and ContainerWindow._RBtnSuppressClose[id]
            if sup then
                local now = (Interface and Interface.TimeSinceLogin) or 0
                if sup.suppressUp then
                    sup.suppressUp = false
                    return
                end
                if (sup.fastLootGraceUntil or 0) >= now then
                    return
                end
            end
            ContainerWindow.CloseContainerById(id, dialog)
        end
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
            local isTransient = openInfo and (not openInfo.isCorpse) and ContainerWindow.IsTransientWorldContainer(id, openInfo)
            if openInfo and not openInfo.isCorpse and not isTransient then
                openInfo.cascading = false
            end
            ContainerWindow.SaveContainerPosition(id, false)
        end
        local openInfo = id and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[id]
        local isSharedBase = openInfo and (openInfo.isCorpse == true or ContainerWindow.IsTransientWorldContainer(id, openInfo))
        if (not isSharedBase) and WindowUtils and WindowUtils.SaveWindowPosition then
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

    if ContainerWindow._ScrollSyncInSetup and ContainerWindow._ScrollSyncInSetup[id] then
        return
    end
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
-- 9B. BUG-235: Login Sub-Container Auto Hierarchical Silent Scan (BFS)
--     Depth: OFF(0) / 1 / 2 / 3 | Safe 6-Guard OPL Filter | ActionGate Paced
----------------------------------------------------------------
ContainerWindow.SilentScanIds = ContainerWindow.SilentScanIds or {}
ContainerWindow.LoginScan     = ContainerWindow.LoginScan or {
    active         = false,
    manual         = false,
    queue          = {},
    visited        = {},
    openedCount    = 0,
    maxDepth       = 0,
    maxItems       = 20,
    startedAt      = 0,
    currentId      = 0,
    currentDepth   = 0,
    currentSentAt  = 0,
    currentDispatched = false,
    oplWaitId      = 0,
    oplWaitStart   = 0,
    oplWaitRegByUs = false,
    lastSendAt     = -999,
    done           = false,
}

local TRAP_OR_LOCK_TIDS = {
    [1049755] = true, [1049756] = true, [1049757] = true, [1049758] = true,
    [1049759] = true, [1049760] = true, [1049761] = true, [1049762] = true,
    [1041602] = true, [501747]  = true, [1072245] = true,
}

local function ReleaseTempScanOPL(objId, regByUs)
    if not regByUs or not objId or objId <= 0 then return end
    if not (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objId]) then return end
    if WindowData.ItemProperties.CurrentHover == objId then return end
    local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(objId))
        or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[objId] ~= nil)
    if not isPinned and UnregisterWindowData then
        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objId)
    end
end

local function InspectContainerOPLForAutoScan(pData, objId)
    local hasTids = (type(pData) == "table" and type(pData.PropertiesTids) == "table" and #pData.PropertiesTids > 0)
    local hasList = (type(pData) == "table" and type(pData.PropertiesList) == "table" and #pData.PropertiesList > 0)
    local numObjId = tonumber(objId) or 0

    -- [BUG-646 Layer 1] Resolve WindowData.ObjectInfo[numObjId] even when OPL (pData) is nil/uncached!
    -- First Aid Belt & Quiver can be safely identified from ObjectInfo alone without waiting for Packet 0xD6.
    local inf = nil
    local tmpObjReg = false
    if numObjId > 0 and WindowData and WindowData.ObjectInfo then
        inf = WindowData.ObjectInfo[numObjId]
        if not inf and RegisterWindowData then
            pcall(RegisterWindowData, WindowData.ObjectInfo.Type, numObjId)
            inf = WindowData.ObjectInfo[numObjId]
            tmpObjReg = true
        end
    end
    local function releaseTempObjInfo()
        if tmpObjReg and numObjId > 0 and UnregisterWindowData and WindowData and WindowData.ObjectInfo then
            local canUnreg = (not ContainerWindow.CanUnregisterObjectInfo) or ContainerWindow.CanUnregisterObjectInfo(numObjId)
            if canUnreg then
                pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, numObjId)
            end
        end
    end

    if not hasTids and not hasList and not inf then
        return false, false, nil
    end

    local isContainer = false
    local isHazardous = false
    local curItems    = nil

    -- 1. Check TIDs directly for container Contents TIDs, Quiver TIDs, and Trap/Lock TIDs
    if hasTids then
        for i = 1, #pData.PropertiesTids do
            local tid = tonumber(pData.PropertiesTids[i]) or 0
            if tid == 1072241 or tid == 1073839 or tid == 1073840 or tid == 1073841
                or tid == 1075085 or tid == 1075265 or tid == 1075266 or tid == 1075208
            then
                isContainer = true
            end
            if TRAP_OR_LOCK_TIDS[tid] then
                isHazardous = true
            end
            if not isHazardous and tid > 0 and GetStringFromTid then
                local okW, tw = pcall(GetStringFromTid, tid)
                if okW and tw and tw ~= L"" then
                    local ts = (Artemis and Artemis.S and Artemis.S(tw)) or ""
                    if ts ~= "" then
                        local low = string.lower(ts)
                        if string.find(low, "trapped", 1, true) or string.find(low, "locked", 1, true)
                            or string.find(ts, "罠", 1, true) or string.find(ts, "ロック", 1, true)
                            or string.find(ts, "封印", 1, true) then
                            isHazardous = true
                        end
                    end
                end
            end
        end
    end

    -- 1b. [BUG-644 / BUG-646] Recognize First Aid Belt & Quiver from ObjectInfo OR OPL (even when pData == nil)
    local isSpecialCont = false
    if ItemProperties then
        if ItemProperties.IsFirstAidBeltItem then
            local okB, isB = pcall(ItemProperties.IsFirstAidBeltItem, inf, pData)
            if okB and isB == true then isSpecialCont = true end
        end
        if not isSpecialCont and ItemProperties.IsQuiverItem then
            local okQ, isQ = pcall(ItemProperties.IsQuiverItem, inf, pData)
            if okQ and isQ == true then isSpecialCont = true end
        end
    end
    if not isSpecialCont and inf and inf.name and inf.name ~= L"" then
        local ns = (Artemis and Artemis.S and Artemis.S(inf.name)) or tostring(inf.name)
        if ns ~= "" then
            local low = string.lower(ns)
            if string.find(low, "first aid belt", 1, true)
                or string.find(ns, "応急処置ベルト", 1, true) -- loc-skip:opl-match
                or string.find(low, "quiver", 1, true)
                or string.find(ns, "矢筒", 1, true) -- loc-skip:opl-match
            then
                isSpecialCont = true
            end
        end
    end
    if not isSpecialCont and hasList then
        for i = 1, #pData.PropertiesList do
            local pw = pData.PropertiesList[i]
            if pw and pw ~= L"" then
                local ps = (Artemis and Artemis.S and Artemis.S(pw)) or ""
                if ps ~= "" then
                    local low = string.lower(ps)
                    if string.find(low, "first aid belt", 1, true)
                        or string.find(ps, "応急処置ベルト", 1, true) -- loc-skip:opl-match
                        or string.find(low, "quiver", 1, true)
                        or string.find(ps, "矢筒", 1, true) -- loc-skip:opl-match
                    then
                        isSpecialCont = true
                        break
                    end
                end
            end
        end
    end
    if isSpecialCont then
        isContainer = true
    end

    -- 2. Extract current item count (~1_COUNT~) from Contents TID params
    local params = type(pData) == "table" and pData.PropertiesTidsParams or nil
    if params then
        for i = 1, #params do
            local p = params[i]
            local pStr = (p ~= nil) and tostring(p) or ""
            if string.sub(pStr, 1, 1) == "@" then
                local tidNum = tonumber(string.sub(pStr, 2))
                if tidNum == 1072241 or tidNum == 1073839 or tidNum == 1073840 or tidNum == 1073841 then
                    isContainer = true
                    local rawCur = string.gsub(tostring(params[i + 1] or ""), ",", "")
                    local q = tonumber(rawCur)
                    if q ~= nil then
                        curItems = math.floor(q)
                    end
                end
            end
        end
    end
    if curItems == nil and isContainer and type(pData) == "table" and ItemProperties and ItemProperties.BuildParamsArray then
        local okM, pMap = pcall(ItemProperties.BuildParamsArray, pData)
        if okM and pMap then
            for _, tid in ipairs({ 1072241, 1073839, 1073840, 1073841 }) do
                local tTbl = pMap[tid]
                if type(tTbl) == "table" then
                    local rawVal = tTbl["1_COUNT"] or tTbl["~1_COUNT~"] or tTbl[1]
                    if rawVal ~= nil then
                        local q = tonumber(string.gsub(tostring(rawVal), ",", ""))
                        if q ~= nil then
                            curItems = math.floor(q)
                            break
                        end
                    end
                end
            end
        end
    end
    -- [BUG-644] For First Aid Belt / Quiver, only skip if ResolveSpecialContainerCount explicitly confirms 0 (empty)
    if curItems == nil and isSpecialCont and type(pData) == "table" and ItemProperties and ItemProperties.ResolveSpecialContainerCount then
        local okR, resolvedCnt = pcall(ItemProperties.ResolveSpecialContainerCount, numObjId, pData, inf)
        if okR and resolvedCnt ~= nil then
            curItems = tonumber(resolvedCnt)
        end
    end

    -- 3. Also inspect PropertiesList strings if populated for extra trap/lock safety
    if not isHazardous and hasList then
        for i = 1, #pData.PropertiesList do
            local pw = pData.PropertiesList[i]
            if pw and pw ~= L"" then
                local ps = (Artemis and Artemis.S and Artemis.S(pw)) or ""
                if ps ~= "" then
                    local low = string.lower(ps)
                    if string.find(low, "trapped", 1, true) or string.find(low, "locked", 1, true)
                        or string.find(ps, "罠", 1, true) or string.find(ps, "ロック", 1, true)
                        or string.find(ps, "封印", 1, true) then
                        isHazardous = true
                        break
                    end
                end
            end
        end
    end

    releaseTempObjInfo()
    return isContainer, isHazardous, curItems
end
ContainerWindow._InspectContainerOPLForAutoScan = InspectContainerOPLForAutoScan

function ContainerWindow.GetLoginSubBagScanDepth()
    local raw = nil
    if Artemis and Artemis.Settings and Artemis.Settings.Get then
        raw = Artemis.Settings.Get("Container", "LoginSubBagScanDepth", "0")
    elseif Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
        raw = Artemis.DataStore.LoadString("Container_LoginSubBagScanDepth", "0")
    end
    local d = math.floor(tonumber(raw) or 0)
    if d < 0 then d = 0 end
    if d > 3 then d = 3 end
    return d
end

local function IsLoginScanPausedByPlayerState()
    if IsPlayerDead then
        local okD, dead = pcall(IsPlayerDead)
        if okD and dead == true then return true end
    end
    if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true then
        return true
    end
    if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
        return true
    end
    if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
        return true
    end
    return false
end

local function EnqueueChildSubContainers(scan, parentId, nextDepth)
    if nextDepth > (scan.maxDepth or 0) then return end
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[parentId]
    local items = cData and cData.ContainedItems
    if not items then return end
    local bpId = ContainerWindow.PlayerBackpack or 0
    for i = 1, #items do
        local entry = items[i]
        local oid = entry and tonumber(entry.objectId) or 0
        if oid > 0 and oid ~= bpId and oid ~= ContainerWindow.PlayerBank and not scan.visited[oid] then
            if not (Interface and tonumber(Interface.TrapBoxID) == oid) then
                scan.visited[oid] = true
                scan.queue[#scan.queue + 1] = { id = oid, depth = nextDepth }
            end
        end
    end
end

local function FinishLoginSubBagScan(scan)
    if scan.oplWaitId and scan.oplWaitId > 0 then
        ReleaseTempScanOPL(scan.oplWaitId, scan.oplWaitRegByUs)
        scan.oplWaitId      = 0
        scan.oplWaitRegByUs = false
    end
    local opened   = scan.openedCount or 0
    local depth    = scan.maxDepth or 1
    local isManual = (scan.manual == true)

    scan.active            = false
    scan.manual            = false
    scan.done              = true
    scan.queue             = {}
    scan.currentId         = 0
    scan.currentDepth      = 0
    scan.currentSentAt     = 0
    scan.currentDispatched = false

    -- Immediately refresh all hotbar item stock & quantity readouts!
    if HotbarSystem and HotbarSystem.RefreshAllQuantitySlots then
        pcall(HotbarSystem.RefreshAllQuantitySlots)
    end

    if opened > 0 or isManual then
        local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
        local msg
        if opened > 0 then
            msg = isEn
                and string.format("[Artemis] Loaded %d sub-container(s) for hotbar sync (depth: %d).", opened, depth)
                or  string.format("[Artemis] サブコンテナ %d 個の中身を読み込みました（深さ: %d階層）。", opened, depth)
        else
            msg = isEn
                and string.format("[Artemis] Sub-container sync complete: no unopened non-empty sub-bags found (depth: %d).", depth)
                or  string.format("[Artemis] サブコンテナ確認完了：未読込の対象サブバッグはありませんでした（深さ: %d階層）。", depth)
        end
        if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
            pcall(WindowUtils.ChatPrint, W(msg), SystemData.ChatLogFilters.SYSTEM)
        elseif TextLogAddEntry and SystemData and SystemData.ChatLogFilters then
            pcall(TextLogAddEntry, "Chat", SystemData.ChatLogFilters.SYSTEM, W(msg))
        end
    end
end

function ContainerWindow.StartLoginSubBagScan(depthOverride, isManual)
    local depth = tonumber(depthOverride)
    if depth == nil then
        depth = ContainerWindow.GetLoginSubBagScanDepth()
        if isManual and depth <= 0 then depth = 1 end
    end
    depth = math.max(0, math.min(3, math.floor(depth)))
    if depth <= 0 then return false end

    local bpId = ContainerWindow.PlayerBackpack or 0
    if bpId <= 0 and WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        local bp = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if bp and tonumber(bp.objectId) and tonumber(bp.objectId) > 0 then
            bpId = tonumber(bp.objectId)
            ContainerWindow.PlayerBackpack = bpId
        end
    end
    if bpId <= 0 then return false end

    local bpData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId]
    if not bpData or not bpData.ContainedItems then
        return false
    end

    local now = (Interface and Interface.TimeSinceLogin) or 0
    local scan = ContainerWindow.LoginScan
    if scan.oplWaitId and scan.oplWaitId > 0 then
        ReleaseTempScanOPL(scan.oplWaitId, scan.oplWaitRegByUs)
    end
    scan.active            = true
    scan.manual            = (isManual == true)
    scan.queue             = {}
    scan.visited           = { [bpId] = true }
    scan.openedCount       = 0
    scan.maxDepth          = depth
    scan.maxItems          = 20
    scan.startedAt         = now
    scan.currentId         = 0
    scan.currentDepth      = 0
    scan.currentSentAt     = 0
    scan.currentDispatched = false
    scan.oplWaitId         = 0
    scan.oplWaitStart      = 0
    scan.oplWaitRegByUs    = false

    -- 1. Equipped waist & cloak containers (EQPOS_WAIST=12 First Aid Belt / EQPOS_CAPE=17 Quiver)
    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        for _, eqPos in ipairs({ EquipmentData.EQPOS_WAIST or 12, EquipmentData.EQPOS_CAPE or 17 }) do
            if not WindowData.PlayerEquipmentSlot[eqPos] and RegisterWindowData then
                pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, eqPos)
            end
            local eqSlot = WindowData.PlayerEquipmentSlot[eqPos]
            local eqId = (eqSlot and tonumber(eqSlot.objectId)) or 0
            if eqId > 0 and eqId ~= bpId and not scan.visited[eqId] then
                if not (Interface and tonumber(Interface.TrapBoxID) == eqId) then
                    scan.visited[eqId] = true
                    scan.queue[#scan.queue + 1] = { id = eqId, depth = 1 }
                end
            end
        end
    end

    -- 2. Main backpack direct children (Depth 1, includes unequipped First Aid Belt / pouches)
    EnqueueChildSubContainers(scan, bpId, 1)

    if #scan.queue == 0 then
        FinishLoginSubBagScan(scan)
        return true
    end
    return true
end

-- [BUG-644] One-shot silent open fallback for an unloaded First Aid Belt / Quiver
-- (fires when LoginSubBagScan is OFF and user presses belt bandage hotkey before manually opening the belt)
ContainerWindow._OneShotSilentId     = ContainerWindow._OneShotSilentId     or 0
ContainerWindow._OneShotSilentSentAt = ContainerWindow._OneShotSilentSentAt or 0
ContainerWindow._LastOneShotSilentAt = ContainerWindow._LastOneShotSilentAt or {}

-- [BUG-646 Layer 2] Arm silent capture ONLY (without calling Lua UserActionUseItem) so C++ native
-- macro Step 2 TYPE_USE_ITEM(beltId) can open the container bypassing [+0x5c2] with zero window flicker.
function ContainerWindow.ArmSilentSingleSubBagCapture(oid)
    oid = tonumber(oid) or 0
    if oid <= 0 then return false end
    local dNow = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    ContainerWindow.SilentScanIds = ContainerWindow.SilentScanIds or {}
    ContainerWindow.SilentScanIds[oid] = {
        expireAt       = dNow + 3.0,
        wasAlreadyOpen = (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[oid] ~= nil),
        depth          = 1,
        oneShot        = true,
    }
    ContainerWindow._OneShotSilentId     = oid
    ContainerWindow._OneShotSilentSentAt = dNow
    return true
end

function ContainerWindow.RequestSilentSingleSubBagOpen(oid)
    oid = tonumber(oid) or 0
    if oid <= 0 then return false end
    if ContainerWindow.LoginScan and ContainerWindow.LoginScan.active then return false end
    if ContainerWindow._OneShotSilentId and ContainerWindow._OneShotSilentId > 0 then return false end
    if IsLoginScanPausedByPlayerState() then return false end

    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    local lastAt = ContainerWindow._LastOneShotSilentAt[oid]
    if lastAt and (now - lastAt) < 3.0 then
        return false
    end
    ContainerWindow._LastOneShotSilentAt[oid] = now

    local function dispatchOneShot()
        if IsLoginScanPausedByPlayerState() then return false end
        ContainerWindow.ArmSilentSingleSubBagCapture(oid)
        if UserActionUseItem then
            pcall(UserActionUseItem, oid, false)
        end
        return true
    end

    local AG = Artemis and Artemis.ActionGate
    if AG and AG.Enqueue then
        local okQ = AG.Enqueue("itemUse", "SingleSilentSubBag_" .. tostring(oid), dispatchOneShot, {
            label        = "BeltSilentLoad",
            retryOnFalse = false,
        })
        if okQ then return true end
    end
    return dispatchOneShot()
end

function ContainerWindow.StepLoginSubBagScan(now)
    -- [BUG-644] Complete any active one-shot silent sub-bag load (0.00ms when idle)
    if ContainerWindow._OneShotSilentId and ContainerWindow._OneShotSilentId > 0 then
        local cid = ContainerWindow._OneShotSilentId
        local rec = ContainerWindow.SilentScanIds and ContainerWindow.SilentScanIds[cid]
        local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
        local hasContents = (cData ~= nil and cData.ContainedItems ~= nil)
        local arrived = rec and (
            (rec.contentsArrivedAt and (now - rec.contentsArrivedAt) >= 0.06)
            or (hasContents and rec.windowOpenedAt and (now - rec.windowOpenedAt) >= 0.10)
            or (hasContents and (now - (ContainerWindow._OneShotSilentSentAt or now)) >= 0.25)
        )
        local timedOut = (now - (ContainerWindow._OneShotSilentSentAt or now)) >= 2.2
        if arrived or timedOut then
            if hasContents then
                ContainerWindow.SnapshotPlayerSubBagItems(cid, true)
                if HotbarSystem and HotbarSystem.RefreshAllQuantitySlots then
                    pcall(HotbarSystem.RefreshAllQuantitySlots)
                end
            end
            if rec and not rec.wasAlreadyOpen then
                local wName = "ContainerWindow_" .. tostring(cid)
                if DoesWindowNameExist and DoesWindowNameExist(wName) then
                    pcall(DestroyWindow, wName)
                end
            end
            if ContainerWindow.SilentScanIds then
                ContainerWindow.SilentScanIds[cid] = nil
            end
            ContainerWindow._OneShotSilentId     = 0
            ContainerWindow._OneShotSilentSentAt = 0
        end
    end

    local scan = ContainerWindow.LoginScan
    if not scan then return end

    -- Auto-start once after login (>= 1.5s) when configured to 1..3 levels (0.00ms when OFF or done!)
    if not scan.active then
        if scan.done then return end
        local cfgDepth = ContainerWindow.GetLoginSubBagScanDepth()
        if cfgDepth <= 0 then return end
        if now < 1.50 then return end
        if IsLoginScanPausedByPlayerState() then return end
        ContainerWindow.StartLoginSubBagScan(cfgDepth, false)
        return
    end

    -- Pause safely during war mode, death, targeting, or item dragging
    if IsLoginScanPausedByPlayerState() then
        return
    end

    -- Case A: Waiting for an in-flight container open response
    if scan.currentId and scan.currentId > 0 then
        local cid = scan.currentId
        local rec = ContainerWindow.SilentScanIds and ContainerWindow.SilentScanIds[cid]
        local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
        local hasContents = (cData ~= nil and cData.ContainedItems ~= nil)
        local arrived = rec and (
            (rec.contentsArrivedAt and (now - rec.contentsArrivedAt) >= 0.06)
            or (hasContents and rec.windowOpenedAt and (now - rec.windowOpenedAt) >= 0.10)
            or (hasContents and scan.currentDispatched and (now - (scan.currentSentAt or now)) >= 0.25)
        )
        local timedOut = scan.currentDispatched and ((now - (scan.currentSentAt or now)) >= 2.0)

        if arrived or timedOut then
            if hasContents then
                -- BUG-398: Capture ObjectInfo meta BEFORE DestroyWindow & queue silent charge OPL probes for tier-2 sub-bags (depth == 1)
                ContainerWindow.SnapshotPlayerSubBagItems(cid, true)
                if (scan.currentDepth or 1) == 1 then
                    ContainerWindow.QueueSilentSubBagChargeProbes(cid)
                end
                EnqueueChildSubContainers(scan, cid, (scan.currentDepth or 1) + 1)
                scan.openedCount = (scan.openedCount or 0) + 1
            end
            if rec and not rec.wasAlreadyOpen then
                local wName = "ContainerWindow_" .. tostring(cid)
                if DoesWindowNameExist(wName) then
                    pcall(DestroyWindow, wName)
                end
            end
            if ContainerWindow.SilentScanIds then
                ContainerWindow.SilentScanIds[cid] = nil
            end
            scan.currentId         = 0
            scan.currentDepth      = 0
            scan.currentSentAt     = 0
            scan.currentDispatched = false
        end
        return
    end

    -- Case B: Check max container open limit or empty queue
    if (scan.openedCount or 0) >= (scan.maxItems or 20) or #(scan.queue or {}) == 0 then
        FinishLoginSubBagScan(scan)
        return
    end

    -- Case C: Inspect front candidate via 6-guard OPL filter
    local cand = scan.queue[1]
    local oid  = cand and cand.id or 0
    local dep  = cand and cand.depth or 1
    if oid <= 0 then
        table.remove(scan.queue, 1)
        return
    end

    -- Fast-path if already loaded in client memory (no server UseItem packet needed; still check OPL if present)
    local existingCData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[oid]
    if existingCData and existingCData.ContainedItems then
        local pDataEx = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
        local _, isHazEx = InspectContainerOPLForAutoScan(pDataEx, oid)
        table.remove(scan.queue, 1)
        if not isHazEx then
            ContainerWindow.SnapshotPlayerSubBagItems(oid, true)
            if dep == 1 then
                ContainerWindow.QueueSilentSubBagChargeProbes(oid)
            end
            EnqueueChildSubContainers(scan, oid, dep + 1)
        end
        return
    end

    -- [BUG-646 Layer 1] Check ObjectInfo-identifiable special containers (First Aid Belt / Quiver) BEFORE
    -- waiting 0.50s for OPL, because UOSA.exe never sends Packet 0xD6 on unhovered login items!
    local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
    local preIsCont, preIsHaz, preCurItems = false, false, nil
    if not (pData and pData.PropertiesTids and #pData.PropertiesTids > 0) then
        preIsCont, preIsHaz, preCurItems = InspectContainerOPLForAutoScan(pData, oid)
        if not preIsCont then
            if scan.oplWaitId ~= oid then
                if scan.oplWaitId and scan.oplWaitId > 0 then
                    ReleaseTempScanOPL(scan.oplWaitId, scan.oplWaitRegByUs)
                end
                local wasReg = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid] ~= nil)
                if not wasReg and WindowData and WindowData.ItemProperties and RegisterWindowData then
                    pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                end
                scan.oplWaitId      = oid
                scan.oplWaitStart   = now
                scan.oplWaitRegByUs = (not wasReg)
                return
            elseif (now - (scan.oplWaitStart or now)) < 0.50 then
                return
            else
                -- OPL timed out -> skip safely (never blind-open unknown item!)
                ReleaseTempScanOPL(oid, scan.oplWaitRegByUs)
                scan.oplWaitId      = 0
                scan.oplWaitRegByUs = false
                table.remove(scan.queue, 1)
                return
            end
        end
    end

    -- Evaluate strict container / trap / lock / non-empty rules (incl. First Aid Belt & Quiver)
    local isCont, isHaz, curItems
    if preIsCont then
        isCont, isHaz, curItems = preIsCont, preIsHaz, preCurItems
    else
        isCont, isHaz, curItems = InspectContainerOPLForAutoScan(pData, oid)
    end
    if scan.oplWaitId == oid then
        ReleaseTempScanOPL(oid, scan.oplWaitRegByUs)
        scan.oplWaitId      = 0
        scan.oplWaitRegByUs = false
    end

    table.remove(scan.queue, 1)

    -- Skip non-containers, trapped/locked boxes, and confirmed empty containers (0 items)!
    if (not isCont) or isHaz or (curItems ~= nil and curItems <= 0) then
        return
    end

    -- Dispatch silent open via ActionGate (or 0.85s fallback spacing)
    local function dispatchSilentOpen()
        if not scan.active or IsLoginScanPausedByPlayerState() then
            return false
        end
        local dNow = (Interface and Interface.TimeSinceLogin) or 0
        ContainerWindow.SilentScanIds = ContainerWindow.SilentScanIds or {}
        ContainerWindow.SilentScanIds[oid] = {
            expireAt       = dNow + 3.0,
            wasAlreadyOpen = (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[oid] ~= nil),
            depth          = dep,
        }
        scan.currentSentAt     = dNow
        scan.currentDispatched = true
        scan.lastSendAt        = dNow
        if UserActionUseItem then
            pcall(UserActionUseItem, oid, false)
        end
        return true
    end

    scan.currentId         = oid
    scan.currentDepth      = dep
    scan.currentSentAt     = now
    scan.currentDispatched = false

    local AG = Artemis and Artemis.ActionGate
    if AG and AG.Enqueue then
        local okQ = AG.Enqueue("itemUse", "LoginSubBagScan_" .. tostring(oid), dispatchSilentOpen, {
            label        = "SubBagSync",
            retryOnFalse = true,
        })
        if not okQ then
            -- Fallback if ActionGate rejected duplicate/full queue
            if (now - (scan.lastSendAt or -999)) >= 0.85 then
                dispatchSilentOpen()
            else
                scan.currentId = 0
                table.insert(scan.queue, 1, cand)
            end
        end
    else
        if (now - (scan.lastSendAt or -999)) >= 0.85 then
            dispatchSilentOpen()
        else
            scan.currentId = 0
            table.insert(scan.queue, 1, cand)
        end
    end
end

----------------------------------------------------------------
-- 9. Periodic Dirty Container Refresh (Registered on FastTick)
----------------------------------------------------------------
local function IsPlayerGhostNow()
    local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
    if pid ~= 0 and IsPlayerDead then
        local okDead, deadRes = pcall(IsPlayerDead)
        return (okDead and deadRes == true)
    end
    return false
end

local function ResolvePlayerBackpackId(pid, preferFresh)
    local cachedId = tonumber(ContainerWindow.PlayerBackpack) or 0
    if not preferFresh and cachedId > 0 then
        return cachedId
    end
    local bpId = 0
    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        if preferFresh and not WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK] and RegisterWindowData then
            pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
        end
        local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        bpId = (bpSlot and tonumber(bpSlot.objectId)) or 0
    end
    if bpId == 0 and pid and pid > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid] then
        bpId = tonumber(WindowData.Paperdoll[pid].backpackId) or 0
    end
    if bpId == 0 then
        bpId = cachedId
    end
    if bpId > 0 then
        ContainerWindow.PlayerBackpack = bpId
    end
    return bpId
end

function Artemis.ContainerManager.OnFastTick()
    local now = (Interface and Interface.TimeSinceLogin) or 0

    -- BUG-235: Step login silent sub-container hierarchy scan (0.00ms when OFF or completed)
    if ContainerWindow.StepLoginSubBagScan then
        ContainerWindow.StepLoginSubBagScan(now)
    end

    -- BUG-387: Step paced async OPL charge queue (O(1) 0.00ms when idle)
    if ContainerWindow.StepChargeOplQueue then
        ContainerWindow.StepChargeOplQueue(now)
    end
    -- BUG-611: One-shot post-login sweep for any still-unresolved book titles in open containers (0.00ms once done)
    if ContainerWindow.SweepUnresolvedBookTitlesOnce then
        ContainerWindow.SweepUnresolvedBookTitlesOnce(now)
    end

    -- [BUG-388] Debounced crash-safe persist (1.0s debounce, >=3.0s after login, connected only)
    if ContainerWindow._FlushBpOpenStateAt and now >= ContainerWindow._FlushBpOpenStateAt then
        ContainerWindow._FlushBpOpenStateAt = nil
        local pidFlush = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
        if pidFlush > 0 and not (Interface and Interface.IsShuttingDown) and now >= 3.0 then
            if Artemis and Artemis.FlushUserSettingsWithCleanLegacy then
                pcall(Artemis.FlushUserSettingsWithCleanLegacy, false)
            elseif Login and type(Login.org_UserSettingsChanged) == "function" then
                pcall(Login.org_UserSettingsChanged)
            elseif type(UserSettingsChanged) == "function" then
                pcall(UserSettingsChanged)
            end
        end
    end

    -- [BUG-388] Auto-reopen player main backpack on login / UI reload (fallback safety net at 1.2s + ghost wait)
    if Artemis.ContainerManager.CheckInitialBackpackReopen then
        local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
        if playerId ~= 0 and not IsPlayerGhostNow() then
            if not Artemis.ContainerManager._BpReadySeenAt then
                Artemis.ContainerManager._BpReadySeenAt = now
            end
            if (now - Artemis.ContainerManager._BpReadySeenAt) >= 1.20 then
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
                    if not ContainerWindow._BpClosedByUserThisSession and ContainerWindow.GetBackpackOpenState(true) then
                        local bpWin = "ContainerWindow_" .. bpId
                        if DoesWindowNameExist(bpWin) then
                            if not WindowGetShowing(bpWin) then
                                WindowSetShowing(bpWin, true)
                            end
                        else
                            ContainerWindow.PendingReopen = ContainerWindow.PendingReopen or {}
                            if not ContainerWindow.PendingReopen[bpId] then
                                ContainerWindow.PendingReopen[bpId] = {
                                    reopenAt       = now + 0.60,
                                    queuedAt       = now,
                                    attempts       = 0,
                                    maxAttempts    = 15,
                                    isLoginRestore = true,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    -- [BUG-471] Auto-reopen main backpack after resurrection if it was open before death (O(1) state monitor)
    do
        local ps = WindowData and WindowData.PlayerStatus
        local pid = (ps and tonumber(ps.PlayerId)) or 0
        if pid > 0 then
            local maxHp = tonumber(ps.MaxHealth) or 0
            local curHp = tonumber(ps.CurrentHealth) or 0
            local engineDead = IsPlayerGhostNow()
            if maxHp > 0 and curHp > 0 and not engineDead then
                ContainerWindow._ResurrectHasSeenAlive = true
                local bpId = ResolvePlayerBackpackId(pid, false)
                if bpId > 0 then
                    local bpWin = "ContainerWindow_" .. bpId
                    if DoesWindowNameExist(bpWin) and WindowGetShowing(bpWin) then
                        ContainerWindow._LastBpVisibleAt = now
                    end
                end
                if ContainerWindow._ResurrectWasDead == true then
                    ContainerWindow._ResurrectWasDead = false
                    -- [BUG-601] Suppress false RareDropAlert when insured gear returns to backpack upon resurrection
                    if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.NotifyResurrection then
                        pcall(Artemis.RareDropAlert.NotifyResurrection, 5.0)
                    end
                    if ContainerWindow._BpWasOpenBeforeDeath == true and not ContainerWindow._BpClosedByUserThisSession then
                        ContainerWindow._BpWasOpenBeforeDeath = false
                        local freshBpId = ResolvePlayerBackpackId(pid, true)
                        if freshBpId > 0 then
                            local freshWin = "ContainerWindow_" .. freshBpId
                            if DoesWindowNameExist(freshWin) then
                                if not WindowGetShowing(freshWin) then
                                    WindowSetShowing(freshWin, true)
                                end
                            else
                                ContainerWindow.PendingReopen = ContainerWindow.PendingReopen or {}
                                if not ContainerWindow.PendingReopen[freshBpId] then
                                    ContainerWindow.PendingReopen[freshBpId] = {
                                        reopenAt           = now + 0.60,
                                        queuedAt           = now,
                                        attempts           = 0,
                                        maxAttempts        = 8,
                                        isResurrectRestore = true,
                                    }
                                end
                            end
                        end
                    else
                        ContainerWindow._BpWasOpenBeforeDeath = false
                    end
                end
            elseif ContainerWindow._ResurrectHasSeenAlive and (engineDead or (maxHp > 0 and curHp <= 0)) then
                if not ContainerWindow._ResurrectWasDead then
                    ContainerWindow._ResurrectWasDead = true
                    -- [BUG-601] Pre-seed equipped items & start suppression window on death transition
                    if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.NotifyResurrection then
                        pcall(Artemis.RareDropAlert.NotifyResurrection, 5.0)
                    end
                    local bpId = ResolvePlayerBackpackId(pid, false)
                    local bpWin = (bpId > 0) and ("ContainerWindow_" .. bpId) or nil
                    local bpOpenNow = (bpWin ~= nil and DoesWindowNameExist(bpWin) and WindowGetShowing(bpWin)) == true
                    local recentlyVisible = (not ContainerWindow._BpClosedByUserThisSession)
                        and ((now - (ContainerWindow._LastBpVisibleAt or -999)) <= 1.50)
                    ContainerWindow._BpWasOpenBeforeDeath = (bpOpenNow or recentlyVisible)
                end
            end
        end
    end

    -- [BUG-388 / BUG-471] Process pending container re-opens (ZERO UserSettingsChanged spam + PD->BP serial coordination + staged retry + resurrect restore)
    if ContainerWindow.PendingReopen then
        local pidCoord = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
        for id, req in pairs(ContainerWindow.PendingReopen) do
            if req then
                local maxAtt = req.maxAttempts or 4
                local winName = "ContainerWindow_" .. id
                local isLogin = (req.isLoginRestore == true)
                local isResurrect = (req.isResurrectRestore == true)
                local isAutoRestore = (isLogin or isResurrect)
                -- Only clear PendingReopen after window is back (or already exists for login/resurrect restore)
                if ((req.attempts or 0) >= 1 or isAutoRestore) and DoesWindowNameExist(winName) then
                    if not WindowGetShowing(winName) then
                        WindowSetShowing(winName, true)
                    end
                    ContainerWindow.PendingReopen[id] = nil
                elseif isAutoRestore and ContainerWindow._BpClosedByUserThisSession then
                    ContainerWindow.PendingReopen[id] = nil
                elseif isAutoRestore and IsPlayerGhostNow() then
                    -- Do not waste retry attempts while dead (ghost); resume automatically after resurrection
                    req.reopenAt = now + 1.00
                elseif now >= (req.reopenAt or 0) then
                    local deferUntil = nil
                    if isResurrect then
                        -- Guard against interrupting active item drag or targeting cursor after resurrection
                        local isDragging = (SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE) == true
                        local isTargeting = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) == true
                        if isDragging or isTargeting then
                            deferUntil = now + 0.30
                        end
                    elseif isLogin and (req.attempts or 0) == 0 then
                        -- Serial PD -> BP cooldown guard on first login attempt: wait for PD open (+0.60s), capped at 1.80s
                        local pdPending = (pidCoord > 0 and PaperdollWindow and PaperdollWindow.PendingReopen and PaperdollWindow.PendingReopen[pidCoord] ~= nil)
                        if pdPending and (now - (req.queuedAt or now)) < 1.80 then
                            deferUntil = now + 0.25
                        elseif PaperdollWindow and PaperdollWindow._OpenedAt and (now - PaperdollWindow._OpenedAt) < 0.60 then
                            deferUntil = PaperdollWindow._OpenedAt + 0.60
                        end
                    end
                    if deferUntil then
                        req.reopenAt = deferUntil
                    else
                        req.attempts = (req.attempts or 0) + 1
                        if SystemData and SystemData.Settings and SystemData.Settings.Interface then
                            SystemData.Settings.Interface.LegacyContainers = true
                        end
                        if UserActionUseItem then
                            pcall(UserActionUseItem, id, false)
                        end
                        if req.attempts >= maxAtt then
                            ContainerWindow.PendingReopen[id] = nil
                        elseif isLogin then
                            -- Staged backoff: 1.20s x 4 + 1.50s x 10 (~20-25s total coverage)
                            req.reopenAt = now + ((req.attempts <= 4) and 1.20 or 1.50)
                        elseif isResurrect then
                            req.reopenAt = now + 0.85
                        else
                            req.reopenAt = now + 0.65
                        end
                    end
                end
            end
        end
    end

    for id, info in pairs(ContainerWindow.OpenContainers) do
        if info and not info.inUpdate then
            -- BUG-575 (PB-08): Only run +0.20s/+0.60s follow-up redraws when unresolved ObjectInfo or empty initial packet remains
            if not info.followUp1 and (now - (info.openTime or 0)) >= 0.20 then
                info.followUp1 = true
                if info.needsFollowUp ~= false then
                    info.dirty = 1
                end
            elseif not info.followUp2 and (now - (info.openTime or 0)) >= 0.60 then
                info.followUp2 = true
                if info.needsFollowUp ~= false then
                    info.dirty = 1
                end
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

    -- BUG-234: Poll asynchronous OPL arrival for open small containers (Contents: ~1~/~2~) and re-layout immediately on change
    if ContainerWindow.PendingMaxItemsProps then
        for cid, req in pairs(ContainerWindow.PendingMaxItemsProps) do
            if not req or not ContainerWindow.OpenContainers[cid] or not DoesWindowNameExist("ContainerWindow_" .. cid) then
                if req and req.registeredByUs and WindowData and WindowData.ItemProperties and WindowData.ItemProperties[cid] and WindowData.ItemProperties.CurrentHover ~= cid then
                    local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(cid))
                        or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[cid] ~= nil)
                    if not isPinned and UnregisterWindowData then
                        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, cid)
                    end
                end
                ContainerWindow.PendingMaxItemsProps[cid] = nil
            elseif now >= (req.nextCheckAt or 0) then
                req.attempts = (req.attempts or 0) + 1
                local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[cid]
                if pData and pData.PropertiesTids and #pData.PropertiesTids > 0 then
                    local prevMax = ContainerWindow.DetectedMaxItems and ContainerWindow.DetectedMaxItems[cid] or nil
                    local newMax  = ContainerWindow.ResolveContainerMaxItems(cid)
                    local isLiveOwned = (ContainerWindow.LiveContainerOplRegs and ContainerWindow.LiveContainerOplRegs[cid] == true)
                    if req.registeredByUs and not isLiveOwned and WindowData.ItemProperties.CurrentHover ~= cid then
                        local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(cid))
                            or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[cid] ~= nil)
                        if not isPinned and UnregisterWindowData then
                            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, cid)
                        end
                    end
                    ContainerWindow.PendingMaxItemsProps[cid] = nil
                    local infoC = ContainerWindow.OpenContainers[cid]
                    local newCompact = ContainerWindow.GetCompactSmallLimit(cid)
                    if newMax ~= prevMax or (infoC and infoC.compactMax ~= newCompact) then
                        ContainerWindow.ApplyLayoutForMode(cid)
                        ContainerWindow.UpdateContents(cid, false)
                    end
                elseif req.attempts >= 12 then
                    local isLiveOwned = (ContainerWindow.LiveContainerOplRegs and ContainerWindow.LiveContainerOplRegs[cid] == true)
                    if req.registeredByUs and not isLiveOwned and WindowData and WindowData.ItemProperties and WindowData.ItemProperties[cid] and WindowData.ItemProperties.CurrentHover ~= cid then
                        local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(cid))
                            or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[cid] ~= nil)
                        if not isPinned and UnregisterWindowData then
                            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, cid)
                        end
                    end
                    ContainerWindow.PendingMaxItemsProps[cid] = nil
                else
                    if WindowData and WindowData.ItemProperties and not WindowData.ItemProperties[cid] and RegisterWindowData then
                        pcall(RegisterWindowData, WindowData.ItemProperties.Type, cid)
                        req.registeredByUs = true
                    end
                    req.nextCheckAt = now + 0.15
                end
            end
        end
    end

    -- BUG-324: Watch async protection OPL arrival for non-corpse containers; refresh filter/LootAll once genuine world chest is confirmed
    if ContainerWindow.PendingProtOplWatch then
        for cid, req in pairs(ContainerWindow.PendingProtOplWatch) do
            if not req or not ContainerWindow.OpenContainers[cid] or not DoesWindowNameExist("ContainerWindow_" .. cid) then
                ContainerWindow.PendingProtOplWatch[cid] = nil
            elseif now >= (req.nextCheckAt or 0) then
                req.attempts = (req.attempts or 0) + 1
                if ContainerWindow.IsPlayerBankContainer(cid) or ContainerWindow.IsInPlayerBankHierarchy(cid) then
                    ContainerWindow.PendingProtOplWatch[cid] = nil
                    if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.MarkIgnoredContainerItems then
                        local cDataR = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
                        if cDataR and cDataR.ContainedItems then
                            pcall(Artemis.RareDropAlert.MarkIgnoredContainerItems, cid, cDataR.ContainedItems, cDataR.numItems)
                        end
                    end
                else
                    local isProt, hasOpl, isDragNest = ContainerWindow.IsContainerSecuredOrProtected(cid)
                    if isProt then
                        ContainerWindow.PendingProtOplWatch[cid] = nil
                        if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.MarkIgnoredContainerItems then
                            local cDataR = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
                            if cDataR and cDataR.ContainedItems then
                                pcall(Artemis.RareDropAlert.MarkIgnoredContainerItems, cid, cDataR.ContainedItems, cDataR.numItems)
                            end
                        end
                    elseif hasOpl or isDragNest then
                        ContainerWindow.PendingProtOplWatch[cid] = nil
                        if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.OnWorldLootContainerItems then
                            local cDataR = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
                            if cDataR and cDataR.ContainedItems then
                                pcall(Artemis.RareDropAlert.OnWorldLootContainerItems, cid, cDataR.ContainedItems, cDataR.numItems)
                            end
                        end
                        if ContainerWindow.RefreshContainerFilterVisuals then
                            pcall(ContainerWindow.RefreshContainerFilterVisuals, cid)
                        end
                    elseif req.attempts >= 18 then
                        ContainerWindow.PendingProtOplWatch[cid] = nil
                    else
                        req.nextCheckAt = now + 0.18
                    end
                end
            end
        end
    end

    -- [BUG-629] Refresh sub-container item counts once C++ populates real multi-line OPL (guards against 1-line stub early release)
    if ContainerWindow.PendingSubContProps then
        for oid, req in pairs(ContainerWindow.PendingSubContProps) do
            if not req or not req.containerId or not ContainerWindow.OpenContainers[req.containerId] or not DoesWindowNameExist("ContainerWindow_" .. req.containerId) then
                if not req or req.registeredByUs ~= false then
                    SafeReleaseSubContProp(oid)
                end
                ContainerWindow.PendingSubContProps[oid] = nil
            elseif now >= (req.nextCheckAt or 0) then
                req.attempts = (req.attempts or 0) + 1
                if req.forceRefresh and req.attempts == 1 and WindowData and WindowData.ItemProperties then
                    if ContainerWindow.SetSubContCountCacheEntry then
                        ContainerWindow.SetSubContCountCacheEntry(oid, nil)
                    end
                    SafeReleaseSubContProp(oid)
                    if not WindowData.ItemProperties[oid] and RegisterWindowData then
                        pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                        req.registeredByUs = true
                    end
                end
                local pData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
                local itemObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
                local spCnt, spText, spKind = nil, nil, nil
                if pData and ItemProperties and ItemProperties.ResolveSpecialContainerCount then
                    spCnt, spText, spKind = ItemProperties.ResolveSpecialContainerCount(oid, pData, itemObj)
                end
                local isComplete = IsCompleteSubContProps(pData)
                local hasOpenCont = (ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[oid] ~= nil
                    and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[oid]
                    and WindowData.ContainerWindow[oid].numItems ~= nil)

                if spCnt ~= nil or isComplete or hasOpenCont then
                    if spCnt ~= nil then
                        ContainerWindow.MarkConfirmedSubContainer(oid)
                        ContainerWindow.SetSubContCountCacheEntry(oid, {
                            count = spCnt,
                            text  = spText,
                            kind  = spKind or "container",
                            at    = now,
                        })
                    end
                    ContainerWindow.PendingSubContProps[oid] = nil
                    if not hasOpenCont and req.registeredByUs ~= false then
                        SafeReleaseSubContProp(oid)
                    end
                    ContainerWindow.UpdateObject("ContainerWindow_" .. req.containerId, oid)
                elseif req.attempts >= 12 then
                    if req.registeredByUs ~= false then
                        SafeReleaseSubContProp(oid)
                    end
                    ContainerWindow.PendingSubContProps[oid] = nil
                elseif ItemProperties and ItemProperties.StartSilentOplProbe
                    and ((req.attempts == 1
                        and (not pData
                            or ((not pData.PropertiesTids or #pData.PropertiesTids == 0)
                                and (not pData.PropertiesList or #pData.PropertiesList == 0))))
                        or req.attempts == 3)
                then
                    -- [BUG-630] UOSA.exe does not send Packet 0xD6 for uncached RegisterWindowData alone;
                    -- release registration immediately (0 leak) and hand off to non-hover Silent OPL Probe queue!
                    if req.registeredByUs ~= false then
                        SafeReleaseSubContProp(oid)
                    end
                    ContainerWindow.PendingSubContProps[oid] = nil
                    ContainerWindow.EnqueueSilentSubContProbe(oid, req.containerId, 0)
                else
                    -- Safe bounce re-request at attempts 3 & 6 to recover from 1-line stub OPL under house-secure burst
                    if (req.attempts == 3 or req.attempts == 6) and WindowData and WindowData.ItemProperties then
                        if SafeReleaseSubContProp(oid) and RegisterWindowData then
                            pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                            req.registeredByUs = true
                        end
                    elseif WindowData and WindowData.ItemProperties and not WindowData.ItemProperties[oid] and RegisterWindowData then
                        pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
                        req.registeredByUs = true
                    end
                    req.nextCheckAt = now + 0.15
                end
            end
        end
    end

    -- [BUG-630] Drive serial non-hover silent OPL probe queue for uncached house-secure sub-containers
    if ContainerWindow.ProcessSilentSubContProbeQueue then
        ContainerWindow.ProcessSilentSubContProbeQueue(now)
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
            label     = "サブコンテナ（袋・箱）の枠線強調",
            shortDesc = "バッグ内の小袋・箱だけを橙枠で強調（ルートフィルターと非競合）",
            desc      = "バッグ内の小袋・ポーチ・箱・チェスト（サブコンテナ）だけを橙枠で強調表示します。金貨・消耗品・染色品には着色しないため、ルートフィルターとの色かぶりを防ぎます。",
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
            desc      = "コンテナを開いている間に新しく入ったアイテムをミントグリーン枠で強調します（マウスホバーで解除）。（死体回収など一度に 5 個以上まとめて入った場合は自動で抑止します）",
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
        {
            key       = "WorldChestRightClickLoot",
            label     = "⑦ 宝箱・竜の巣の右クリック高速ルート",
            shortDesc = "DH隠し宝箱・トレハン宝箱・竜の巣も右クリックで自バッグへルート",
            desc      = "死体に加え、DH隠し宝箱・トレハン宝箱・竜の巣のアイテムも右クリックで自バックパックへ高速ルートします。家のセキュア箱・ロックダウン箱（中の小袋含む）・銀行・自バッグは自動除外されます。Shift+右クリックで通常メニューを開けます。",
            type      = "boolean",
            default   = true,
            onChange  = function(val)
                ContainerWindow.EnableWorldChestRightClickLoot = (val == true)
            end,
        },
        {
            key       = "ContainerBgOpacity",
            label     = "⑧ コンテナ背景の透過度（黒の濃さ）",
            shortDesc = "全コンテナ背景の黒の濃さを調整",
            desc      = "バックパック・小袋・銀行・セキュア・宝箱・死体（グリッド・リスト表示）の透過ブラック背景の不透明度を 55%（透過強）／ 72%（標準）／ 88%（濃め）から選択します。全7テーマから独立して維持されます。",
            type      = "string",
            default   = "72",
            choices   = { "55", "72", "88" },
            onChange  = function(val)
                if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
                    Artemis.DataStore.SaveString("Container_BgOpacity", tostring(val or "72"))
                end
                ContainerWindow.RefreshAllOpenVisuals()
            end,
        },
        {
            key       = "ContainerItemGlow",
            label     = "⑨ アイテム背面グロー（黒アイテム視認補助）",
            shortDesc = "アイテム背面の淡い光彩で黒装備・暗いアイテムを見やすく強調",
            desc      = "グリッドおよびリスト表示のアイテム背面にニュートラルシルバーの柔らかな光彩を敷き、黒い装備やシャドウ鉄・暗い本の輪郭を浮かび上がらせます（空きスロットやフィルタ非一致時は自動消灯）。",
            type      = "string",
            default   = "normal",
            choices   = { "off", "soft", "normal", "strong" },
            onChange  = function(val)
                if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
                    Artemis.DataStore.SaveString("Container_ItemGlow", tostring(val or "normal"))
                end
                ContainerWindow.RefreshAllOpenVisuals()
            end,
        },
        {
            key       = "BackpackInsuredMark",
            label     = "バックパック内の保険（Insured）マーク表示",
            shortDesc = "自バックパック（サブバッグ含む）内の保険付きアイテム右下にPDと同じマークを表示",
            desc      = "自分のバックパックおよび配下のサブバッグ内にある保険（Insured）付きアイテムのグリッド右下に、ペーパードールと同じマークを表示します（未保険アイテムには表示しません）。",
            type      = "boolean",
            default   = true,
            onChange  = function() ContainerWindow.RefreshAllOpenGrids() end,
        },
        {
            key       = "BackpackBlessedMark",
            label     = "バックパック内のBlessed属性マーク表示",
            shortDesc = "自バックパック（サブバッグ含む）内のBlessedアイテム右下にPDと同じ水色マークを表示",
            desc      = "自分のバックパックおよび配下のサブバッグ内にあるBlessed属性アイテムのグリッド右下に、ペーパードールと同じ水色マークを表示します（シャード帰属のみ・Cursedは対象外）。",
            type      = "boolean",
            default   = false,
            onChange  = function() ContainerWindow.RefreshAllOpenGrids() end,
        },
        {
            key       = "GridBookTitles",
            label     = "ルーンブック／アトラスのタイトルをグリッド下部に表示",
            shortDesc = "コンテナのグリッド枠下部に本のタイトル（全角日本語対応）を表示",
            desc      = "バックパックやコンテナのグリッド表示で、ルーンブックおよびルニックアトラスの枠下部に本のタイトル（全角日本語対応）を半透明帯付きで表示します。Blessed 盾アイコン表示時は自動で右上へ退避して重なりを防ぎます。",
            type      = "boolean",
            default   = true,
            onChange  = function() ContainerWindow.RefreshAllOpenGrids() end,
        },
        {
            key       = "LootBagHighlightColor",
            label     = "ルートバッグの背景・枠色",
            shortDesc = "ルート先指定サブバッグのグリッド背景色を選択（既定：紫）",
            desc      = "死体ルート先に登録したサブバッグ（Action 5740）のグリッド背景色・枠色を選択します。通常コンテナ（オレンジ茶）・新規アイテム（緑）・ホバー（水色）と区別しやすい 3 色から選べ、バッグ本体の色は変えずに下端へ LOOT ラベルを表示します。",
            type      = "string",
            default   = "purple",
            choices   = { "purple", "blue", "ruby" },
            onChange  = function(val)
                if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
                    Artemis.DataStore.SaveString("Container_LootBagHighlightColor", tostring(val or "purple"))
                end
                ContainerWindow.RefreshAllOpenGrids()
            end,
        },
        {
            key       = "LoginSubBagScanDepth",
            label     = "⑩ ログイン時サブバッグ自動読込（ホットバー残数同期）",
            shortDesc = "ログイン後に指定階層までのサブコンテナを裏で読み込み残数を同期",
            desc      = "ログイン完了後、バックパック内（未装備の応急処置ベルト・ポーチ等）および腰装備コンテナを 1〜3 階層まで自動でサイレント読込し、一度も手動で開かずにホットバーのアイテム有無・残数や包帯マクロを使えるようにします。罠箱・ロック箱・空コンテナは自動で除外します（上限20個・戦闘/操作時は自動一時停止）。",
            type      = "string",
            default   = "0",
            choices   = { "0", "1", "2", "3" },
            onChange  = function(val)
                local d = math.max(0, math.min(3, math.floor(tonumber(val) or 0)))
                if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
                    Artemis.DataStore.SaveString("Container_LoginSubBagScanDepth", tostring(d))
                end
                if d >= 1 and ContainerWindow.StartLoginSubBagScan then
                    ContainerWindow.StartLoginSubBagScan(d, true)
                end
            end,
        },
    })
end

function Artemis.ContainerManager.OnCharacterSettingsReady()
    local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.LegacyContainers = true
    end
    local wantOpen = ContainerWindow.GetBackpackOpenState(true)
    if Interface then
        Interface.BackpackOpen = wantOpen
    end

    local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
    local bpId = tonumber(ContainerWindow.PlayerBackpack) or 0
    if bpId == 0 and WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        if not WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK] then
            pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
        end
        local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        bpId = (bpSlot and tonumber(bpSlot.objectId)) or 0
    end
    if bpId == 0 and playerId > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[playerId] then
        bpId = tonumber(WindowData.Paperdoll[playerId].backpackId) or 0
    end
    if bpId == 0 then
        -- Backpack ID not yet available; keep CheckInitialBackpackReopen active for FastTick
        Artemis.ContainerManager.CheckInitialBackpackReopen = true
        return
    end
    ContainerWindow.PlayerBackpack = bpId
    Artemis.ContainerManager.CheckInitialBackpackReopen = false

    if ContainerWindow._BpClosedByUserThisSession or not wantOpen then
        if ContainerWindow.PendingReopen and ContainerWindow.PendingReopen[bpId] and ContainerWindow.PendingReopen[bpId].isLoginRestore then
            ContainerWindow.PendingReopen[bpId] = nil
        end
        return
    end

    local bpWin = "ContainerWindow_" .. bpId
    if DoesWindowNameExist(bpWin) then
        if not WindowGetShowing(bpWin) then
            WindowSetShowing(bpWin, true)
        end
        if ContainerWindow.PendingReopen then
            ContainerWindow.PendingReopen[bpId] = nil
        end
    else
        ContainerWindow.PendingReopen = ContainerWindow.PendingReopen or {}
        if not ContainerWindow.PendingReopen[bpId] then
            ContainerWindow.PendingReopen[bpId] = {
                reopenAt       = now + 0.60,
                queuedAt       = now,
                attempts       = 0,
                maxAttempts    = 15,
                isLoginRestore = true,
            }
        end
    end
end

ContainerWindow.BANK_SLOT_EVT_WIN = "ArtemisBankSlotEventListener"

function Artemis.ContainerManager.Initialize()
    ContainerWindow.RegisterSettingsModule()

    -- BUG-388: Assign LegacyContainers=true without premature UserSettingsChanged() during early boot
    if SystemData and SystemData.Settings and SystemData.Settings.Interface then
        SystemData.Settings.Interface.LegacyContainers = true
    end

    if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
        if EquipmentData.EQPOS_BANK then
            RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BANK)
        end
        local bp = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
        if bp and bp.objectId and bp.objectId ~= 0 then
            ContainerWindow.PlayerBackpack = bp.objectId
        end
        ContainerWindow.ResolvePlayerBankId()
        -- [BUG-631] Isolate EQPOS_BANK listener onto a dedicated hidden 1x1 window (NEVER register
        -- PlayerEquipmentSlot.Event on "Root", which collides with EquipmentData.UpdateWeaponAbilities!)
        if WindowData.PlayerEquipmentSlot.Event and WindowRegisterEventHandler and not ContainerWindow._BankSlotEventRegistered then
            local evWin = ContainerWindow.BANK_SLOT_EVT_WIN
            if not DoesWindowNameExist(evWin) and CreateWindowFromTemplate then
                pcall(CreateWindowFromTemplate, evWin, "ArtemisSolidRectTemplate", "Root")
            end
            if DoesWindowNameExist(evWin) then
                if WindowSetDimensions then pcall(WindowSetDimensions, evWin, 1, 1) end
                if WindowSetHandleInput then pcall(WindowSetHandleInput, evWin, false) end
                if WindowSetShowing then pcall(WindowSetShowing, evWin, false) end
                if WindowUnregisterEventHandler then
                    pcall(WindowUnregisterEventHandler, evWin, WindowData.PlayerEquipmentSlot.Event)
                end
                pcall(WindowRegisterEventHandler, evWin, WindowData.PlayerEquipmentSlot.Event, "ContainerWindow.OnPlayerEquipmentSlotUpdate")
                ContainerWindow._BankSlotEventRegistered = true
            end
        end
    end

    if Interface then
        Interface.BackpackOpen = ContainerWindow.GetBackpackOpenState(true)
    end
    ContainerWindow._BpClosedByUserThisSession  = false
    ContainerWindow._FlushBpOpenStateAt         = nil
    -- BUG-471: Runtime flags for resurrection backpack auto-restore
    ContainerWindow._ResurrectHasSeenAlive      = false
    ContainerWindow._ResurrectWasDead           = false
    ContainerWindow._LastBpVisibleAt            = -999
    ContainerWindow._BpWasOpenBeforeDeath       = false
    Artemis.ContainerManager._BpReadySeenAt     = nil
    Artemis.ContainerManager.CheckInitialBackpackReopen = true

    if Artemis.Scheduler then
        Artemis.Scheduler.Register("ContainerManagerDirtySync", "fast", Artemis.ContainerManager.OnFastTick)
    end
end

function Artemis.ContainerManager.Shutdown()
    if Artemis.Scheduler then
        Artemis.Scheduler.Unregister("ContainerManagerDirtySync")
    end
    -- [BUG-631] Cleanly unregister & destroy dedicated EQPOS_BANK listener window
    if ContainerWindow._BankSlotEventRegistered then
        local evWin = ContainerWindow.BANK_SLOT_EVT_WIN
        if evWin and DoesWindowNameExist(evWin) then
            if WindowData and WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot.Event and WindowUnregisterEventHandler then
                pcall(WindowUnregisterEventHandler, evWin, WindowData.PlayerEquipmentSlot.Event)
            end
            if DestroyWindow then
                pcall(DestroyWindow, evWin)
            end
        end
        ContainerWindow._BankSlotEventRegistered = false
    end
    if ContainerWindow.PendingSubContProps then
        for oid, req in pairs(ContainerWindow.PendingSubContProps) do
            if not req or req.registeredByUs ~= false then
                SafeReleaseSubContProp(oid)
            end
        end
        ContainerWindow.PendingSubContProps = {}
    end
    if ContainerWindow.CancelSilentSubContProbesForContainer then
        ContainerWindow.CancelSilentSubContProbesForContainer(nil)
    end
    ContainerWindow.SubContCountCache           = {}
    ContainerWindow.SubContCountCacheCount      = 0
    ContainerWindow.ConfirmedSubContainers      = {}
    ContainerWindow.ConfirmedSubContainersCount = 0
end

-- [BUG-555] Self-test for Runebook / Runic Atlas OPL title extraction & O(1) objectType filter
function ContainerWindow.RunBookTitleSelfTest()
    local failures = {}
    local function check(cond, msg)
        if not cond then
            failures[#failures + 1] = msg
        end
    end

    check(ContainerWindow.IsBookTitleTargetItem({ objectType = 8901 }) == true, "8901 should match")
    check(ContainerWindow.IsBookTitleTargetItem({ objectType = 39958 }) == true, "39958 should match")
    check(ContainerWindow.IsBookTitleTargetItem({ objectType = 39959 }) == true, "39959 should match")
    check(ContainerWindow.IsBookTitleTargetItem({ objectType = 3701 }) == false, "non-book should not match")

    -- 1. English title via Cliloc 1042971 (highest priority)
    local pEn = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1156443, 1038021, 1072788, 1042971, 1061119 },
        PropertiesList = { L"Runic Atlas", L"Blessed", L"Weight: 1 stone", L"BASE", L"Charges: 50 / 100" },
    })
    check(pEn and pEn.titleW == L"BASE", "EN 1042971 title BASE")

    -- 2. Full-width Japanese title (U+30C6 U+30B9 U+30C8) via 1042971
    local jpTestW = wstring.char(0x30C6, 0x30B9, 0x30C8)
    local pJp = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1041267, 1038021, 1042971 },
        PropertiesList = { L"Runebook", L"Blessed", jpTestW },
    })
    check(pJp and pJp.titleW == jpTestW, "JP full-width 1042971 title")

    -- 3. Mojibake-repaired Japanese title (UTF-8 bytes of U+30C6 U+30B9 U+30C8 widened to Latin-1)
    local jpGarbledW = wstring.char(0xE3, 0x83, 0x86, 0xE3, 0x82, 0xB9, 0xE3, 0x83, 0x88)
    local pFix = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1041267, 1042971 },
        PropertiesList = { L"Runebook", jpGarbledW },
    })
    check(pFix and pFix.titleW == jpTestW, "Mojibake JP title repaired")

    -- 4. Locked Down 1042971 must be skipped so real custom title wins (truncated to 6 units: DUNGEO)
    local pLock = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1041267, 1042971, 1042971 },
        PropertiesList = { L"Runebook", L"Locked Down & Secure", L"DUNGEON" },
    })
    check(pLock and pLock.titleW == L"DUNGEO", "Locked Down skipped and truncated to DUNGEO")

    -- 5. Untitled book -> negative cache (titleW == false)
    local pEmpty = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1041267, 1038021, 1072788, 1061119 },
        PropertiesList = { L"Runebook", L"Blessed", L"Weight: 1 stone", L"Charges: 10 / 10" },
    })
    check(pEmpty and pEmpty.titleW == false, "Untitled book negative-cached as false")

    -- 6. [BUG-556] Long English / wide uppercase / long full-width JP / mixed truncation regression cases
    local pLongEn = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1156443, 1042971 },
        PropertiesList = { L"Runic Atlas", L"PSC-Champion" },
    })
    check(pLongEn and pLongEn.titleW == L"PSC-Ch", "Long EN truncated to PSC-Ch (6 units)")

    local pWide = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1156443, 1042971 },
        PropertiesList = { L"Runic Atlas", L"WWWWWWWW" },
    })
    check(pWide and pWide.titleW == L"WWWWWW", "Wide uppercase truncated to 6 chars before LabelGetTextDimensions clamp")

    -- Long full-width JP: U+30E0 U+30FC U+30F3 U+30B2 U+30FC U+30C8 (ムーンゲート -> ムーン)
    local jpLongW = wstring.char(0x30E0, 0x30FC, 0x30F3, 0x30B2, 0x30FC, 0x30C8)
    local jpHeadW = wstring.char(0x30E0, 0x30FC, 0x30F3)
    local pLongJp = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1041267, 1042971 },
        PropertiesList = { L"Runebook", jpLongW },
    })
    check(pLongJp and pLongJp.titleW == jpHeadW, "Long JP truncated cleanly to 3 full-width chars (6 units)")

    -- Mixed ASCII + JP: "1" (1u) + U+30C6(2u) + U+30B9(2u) + U+30C8(2u) -> "1" + U+30C6 + U+30B9 (5u <= 6u)
    local jpMixW    = wstring.char(0x31, 0x30C6, 0x30B9, 0x30C8)
    local jpMixExpW = wstring.char(0x31, 0x30C6, 0x30B9)
    local pMix = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1041267, 1042971 },
        PropertiesList = { L"Runebook", jpMixW },
    })
    check(pMix and pMix.titleW == jpMixExpW, "Mixed ASCII+JP truncated cleanly at 5 units without breaking UTF-8")

    -- 7. [BUG-611] 1-line stub OPLs must return nil (never permanent titleW=false negative cache)
    local jpRunebookW = wstring.char(0x30EB, 0x30FC, 0x30F3, 0x30D6, 0x30C3, 0x30AF)
    local jpBlessedW  = wstring.char(0x30D6, 0x30EC, 0x30B9, 0x5C5E, 0x6027)
    local jpWeightW   = wstring.char(0x91CD, 0x91CF, 0x3A, 0x20, 0x31, 0x20, 0x30B9, 0x30C8, 0x30FC, 0x30F3)
    local pStubEn1 = ContainerWindow.ExtractBookTitleFromProps({ PropertiesTids = { 1041267 }, PropertiesList = { L"Runebook" } })
    local pStubEn2 = ContainerWindow.ExtractBookTitleFromProps({ PropertiesTids = { 1156443 }, PropertiesList = { L"Runic Atlas" } })
    local pStubJp  = ContainerWindow.ExtractBookTitleFromProps({ PropertiesTids = { 1041267 }, PropertiesList = { jpRunebookW } })
    check(pStubEn1 == nil and pStubEn2 == nil and pStubJp == nil, "BUG611 CaseA: 1-line stub OPL returns nil (not negative-cached)")

    local pUntitledJp = ContainerWindow.ExtractBookTitleFromProps({
        PropertiesTids = { 1041267, 1038021, 1072788 },
        PropertiesList = { jpRunebookW, jpBlessedW, jpWeightW },
    })
    check(pUntitledJp ~= nil and pUntitledJp.titleW == false, "BUG611 CaseA2: 3-line untitled JP book negative-cached as false")

    -- 8. [BUG-611] OnItemOplArrived must NOT prematurely release ChargeInFlight for forBookTitle on tids-only / 1-line stub
    local mockOid = 99961101
    local mockCid = 99961100
    local origInFlight   = ContainerWindow.ChargeInFlight[mockOid]
    local origInCount    = ContainerWindow.ChargeInFlightCount
    local origBookEntry  = ContainerWindow.BookTitleCache[mockOid]
    local origChgEntry   = ContainerWindow.ChargeCache[mockOid]
    local origPriQ       = ContainerWindow.BookTitlePriorityQueue
    local origPriHead    = ContainerWindow.BookTitlePriorityHead
    local origQueued     = ContainerWindow.ChargeQueued[mockOid]
    local ok611, err611 = pcall(function()
        ContainerWindow.SetBookTitleCacheEntry(mockOid, nil)
        ContainerWindow.ChargeInFlight[mockOid] = {
            containerId    = mockCid,
            startedAt      = 0,
            registeredByUs = false,
            allowClosed    = false,
            retries        = 0,
            forProtect     = false,
            forBookTitle   = true,
        }
        ContainerWindow.ChargeInFlightCount = (ContainerWindow.ChargeInFlightCount or 0) + 1
        -- Tids-only arrival: must NOT release ChargeInFlight[mockOid]
        ContainerWindow.OnItemOplArrived(mockOid, { PropertiesTids = { 1041267 }, PropertiesList = {} })
        check(ContainerWindow.ChargeInFlight[mockOid] ~= nil and ContainerWindow.BookTitleCache[mockOid] == nil, "BUG611 CaseB1: tids-only keeps forBookTitle in-flight")
        -- 1-line stub arrival: must NOT release ChargeInFlight[mockOid]
        ContainerWindow.OnItemOplArrived(mockOid, { PropertiesTids = { 1041267 }, PropertiesList = { L"Runebook" } })
        check(ContainerWindow.ChargeInFlight[mockOid] ~= nil and ContainerWindow.BookTitleCache[mockOid] == nil, "BUG611 CaseB2: 1-line stub keeps forBookTitle in-flight")
        -- Full OPL arrival: resolves title and releases ChargeInFlight[mockOid]
        ContainerWindow.OnItemOplArrived(mockOid, { PropertiesTids = { 1041267, 1038021, 1042971 }, PropertiesList = { L"Runebook", L"Blessed", L"BANK" } })
        check(ContainerWindow.ChargeInFlight[mockOid] == nil and ContainerWindow.BookTitleCache[mockOid] and ContainerWindow.BookTitleCache[mockOid].titleW == L"BANK", "BUG611 CaseB3: full OPL resolves title & releases probe")

        -- Priority queue placement check
        ContainerWindow.BookTitlePriorityQueue = {}
        ContainerWindow.BookTitlePriorityHead  = 1
        ContainerWindow.ChargeQueued[mockOid]  = nil
        ContainerWindow.EnqueueChargeOpl(mockOid, mockCid, false, 0, false, true)
        check(#ContainerWindow.BookTitlePriorityQueue == 1 and ContainerWindow.BookTitlePriorityQueue[1].oid == mockOid, "BUG611 CaseC: forBookTitle enqueued in priority queue")
    end)
    ContainerWindow.ChargeInFlight[mockOid] = origInFlight
    ContainerWindow.ChargeInFlightCount     = origInCount
    ContainerWindow.SetBookTitleCacheEntry(mockOid, origBookEntry)
    ContainerWindow.SetChargeCacheEntry(mockOid, origChgEntry)
    ContainerWindow.BookTitlePriorityQueue  = origPriQ
    ContainerWindow.BookTitlePriorityHead   = origPriHead
    ContainerWindow.ChargeQueued[mockOid]   = origQueued
    if not ok611 then
        failures[#failures + 1] = "BUG611 runtime error: " .. tostring(err611)
    end

    return (#failures == 0), failures
end

-- [BUG-563] Regression Self-Test: Official LootBoxID destination routing & Action 5740 icon integrity (5 cases)
function ContainerWindow.RunLootBoxSelfTest()
    local failures = {}
    local function check(cond, msg)
        if not cond then
            failures[#failures + 1] = msg
        end
    end

    local bpId = 8000
    -- Case 1: LootBoxID == 0 -> both normal items and gold route to backpack
    check(ContainerWindow.ResolveLootDestination(3921, 7000, { backpackId = bpId, lootBoxId = 0 }) == bpId, "Case1 normal -> bp")
    check(ContainerWindow.ResolveLootDestination(3821, 7000, { backpackId = bpId, lootBoxId = 0 }) == bpId, "Case1 gold -> bp")

    -- Case 2: LootBoxID == 9001 (owned sub-bag) -> normal items to 9001, gold (3821) to bpId
    local ownedFn = function(id) return id == 9001 end
    check(ContainerWindow.ResolveLootDestination(3921, 7000, { backpackId = bpId, lootBoxId = 9001, hasItemFn = ownedFn }) == 9001, "Case2 normal -> LootBoxID 9001")
    check(ContainerWindow.ResolveLootDestination(3821, 7000, { backpackId = bpId, lootBoxId = 9001, hasItemFn = ownedFn }) == bpId, "Case2 gold 3821 -> bp")

    -- Case 3: LootBoxID == 9002 (banked / missing) -> safe fallback to bpId
    check(ContainerWindow.ResolveLootDestination(3921, 7000, { backpackId = bpId, lootBoxId = 9002, hasItemFn = ownedFn }) == bpId, "Case3 missing bag -> bp fallback")

    -- Case 4: LootBoxID == sourceContainerId (self-reference) -> safe fallback to bpId
    check(ContainerWindow.ResolveLootDestination(3921, 9001, { backpackId = bpId, lootBoxId = 9001, hasItemFn = ownedFn }) == bpId, "Case4 self-reference -> bp fallback")

    -- Case 5: ActionsWindow.ActionData[5740] restored with official iconId 875115
    local act5740 = ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[5740]
    check(act5740 ~= nil and act5740.inActionWindow == true and tonumber(act5740.iconId) == 875115, "Case5 Action 5740 visible with official icon 875115")

    -- Case 6: [BUG-564] 3-color Loot Bag highlight palette resolution & fallback
    local pDef  = ContainerWindow.GetLootBagHighlightPalette("purple")
    local pBlue = ContainerWindow.GetLootBagHighlightPalette("blue")
    local pRuby = ContainerWindow.GetLootBagHighlightPalette("ruby")
    local pBad  = ContainerWindow.GetLootBagHighlightPalette("invalid_key")
    check(pDef and pDef.bdr.r == 184 and pDef.bg.r == 44, "Case6a purple palette")
    check(pBlue and pBlue.bdr.r == 82 and pBlue.bg.b == 74, "Case6b blue palette")
    check(pRuby and pRuby.bdr.r == 235 and pRuby.bg.r == 62, "Case6c ruby palette")
    check(pBad == pDef, "Case6d invalid key falls back to purple")

    return (#failures == 0), failures
end

-- [BUG-629] Regression Self-Test: House-secure sub-container JP wstring category, 1-line stub OPL protection,
-- OnItemOplArrived instant sync & zero ItemProperties registration leak
function ContainerWindow.RunSubContSelfTest()
    local failures = {}
    local function check(cond, msg)
        if not cond then
            failures[#failures + 1] = msg
        end
    end

    -- Case 1: Japanese wstring ("26周年記念ギフトバッグ") & unknown objectType must classify as "container"
    local jpGiftBagW = W("26周年記念ギフトバッグ") -- loc-skip:opl-match
    check(ContainerWindow.ClassifyItemVisualCategory({ objectType = 45508, name = jpGiftBagW }, 99962910) == "container", "BUG629 Case1a: JP wstring gift bag (45508) -> container")
    check(ContainerWindow.ClassifyItemVisualCategory({ objectType = 99999, name = jpGiftBagW }, 99962911) == "container", "BUG629 Case1b: JP wstring gift bag (unknown objType) -> container")
    check(ContainerWindow.ClassifyItemVisualCategory({ objectType = 99999, name = L"Mystery Item" }, 99962912) == "standard", "BUG629 Case1c: Unconfirmed unknown item -> standard")

    -- Case 2 & 3 & 4: 1-line stub OPL protection, OnItemOplArrived instant cache/border sync & zero registration leak
    local mockParentCid = 99962900
    local mockBoxOid    = 99962901
    local mockGiftOid   = 99962902

    local origOpenParent  = ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[mockParentCid]
    local origRegParent   = ContainerWindow.RegisteredItems and ContainerWindow.RegisteredItems[mockParentCid]
    local origLocBox      = ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[mockBoxOid]
    local origLocGift     = ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[mockGiftOid]
    local origObjBox      = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[mockBoxOid]
    local origObjGift     = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[mockGiftOid]
    local origPropsBox    = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mockBoxOid]
    local origPropsGift   = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[mockGiftOid]
    local origRegFn       = RegisterWindowData
    local origUnregFn     = UnregisterWindowData
    local origUpdateObjFn = ContainerWindow.UpdateObject

    local regNet = 0
    local updateCalls = {}
    local ok629, err629 = pcall(function()
        ContainerWindow.OpenContainers  = ContainerWindow.OpenContainers  or {}
        ContainerWindow.RegisteredItems = ContainerWindow.RegisteredItems or {}
        ContainerWindow.ItemLocationMap = ContainerWindow.ItemLocationMap or {}
        WindowData.ObjectInfo           = WindowData.ObjectInfo           or {}
        WindowData.ItemProperties       = WindowData.ItemProperties       or {}

        ContainerWindow.OpenContainers[mockParentCid]  = { isSecureTest = true }
        ContainerWindow.RegisteredItems[mockParentCid] = { [mockBoxOid] = true, [mockGiftOid] = true }
        ContainerWindow.ItemLocationMap[mockBoxOid]    = { containerId = mockParentCid }
        ContainerWindow.ItemLocationMap[mockGiftOid]   = { containerId = mockParentCid }
        WindowData.ObjectInfo[mockBoxOid]  = { objectId = mockBoxOid, objectType = 2472, name = L"wooden box", quantity = 1 }
        WindowData.ObjectInfo[mockGiftOid] = { objectId = mockGiftOid, objectType = 99999, name = L"Anniversary Item", quantity = 1 }
        WindowData.ItemProperties[mockBoxOid]  = nil
        WindowData.ItemProperties[mockGiftOid] = nil
        ContainerWindow.SetSubContCountCacheEntry(mockBoxOid, nil)
        ContainerWindow.SetSubContCountCacheEntry(mockGiftOid, nil)
        if ContainerWindow.ConfirmedSubContainers then
            ContainerWindow.ConfirmedSubContainers[mockBoxOid]  = nil
            ContainerWindow.ConfirmedSubContainers[mockGiftOid] = nil
        end
        if ContainerWindow.PendingSubContProps then
            ContainerWindow.PendingSubContProps[mockBoxOid]  = nil
            ContainerWindow.PendingSubContProps[mockGiftOid] = nil
        end

        RegisterWindowData = function(wType, id)
            if WindowData.ItemProperties and wType == WindowData.ItemProperties.Type and id == mockBoxOid then
                regNet = regNet + 1
                -- Simulate C++ 1-line stub OPL before full 0xD6 packet arrives
                WindowData.ItemProperties[mockBoxOid] = {
                    PropertiesTids = { 1022472 },
                    PropertiesList = { L"wooden box" },
                }
            end
        end
        UnregisterWindowData = function(wType, id)
            if WindowData.ItemProperties and wType == WindowData.ItemProperties.Type and id == mockBoxOid then
                regNet = regNet - 1
                WindowData.ItemProperties[mockBoxOid] = nil
            end
        end
        ContainerWindow.UpdateObject = function(winName, oid)
            updateCalls[oid] = (updateCalls[oid] or 0) + 1
        end

        -- Case 2a: 1-line stub OPL must NOT prematurely unregister; must queue PendingSubContProps
        local cntStub = ContainerWindow.GetSubContainerItemCount(mockBoxOid, WindowData.ObjectInfo[mockBoxOid], mockParentCid, false)
        check(cntStub == nil, "BUG629 Case2a: 1-line stub returns nil")
        check(regNet == 1 and WindowData.ItemProperties[mockBoxOid] ~= nil, "BUG629 Case2b: 1-line stub kept registered (no early release)")
        check(ContainerWindow.PendingSubContProps and ContainerWindow.PendingSubContProps[mockBoxOid] ~= nil, "BUG629 Case2c: 1-line stub queued in PendingSubContProps")

        -- Case 2b: Full OPL arrives via OnItemOplArrived -> caches count=1, confirms container, clears pending & releases registration
        local fullBoxProps = {
            PropertiesTids = { 1022472, 1073841 },
            PropertiesList = { L"wooden box", W("内容: 1/125, 重量: 3") }, -- loc-skip:opl-match
        }
        WindowData.ItemProperties[mockBoxOid] = fullBoxProps
        ContainerWindow.OnItemOplArrived(mockBoxOid, fullBoxProps)
        check(ContainerWindow.SubContCountCache[mockBoxOid] and ContainerWindow.SubContCountCache[mockBoxOid].count == 1, "BUG629 Case2d: SubContCountCache populated with 1")
        check(ContainerWindow.PendingSubContProps[mockBoxOid] == nil, "BUG629 Case2e: PendingSubContProps cleared on OPL arrival")
        check(regNet == 0 and WindowData.ItemProperties[mockBoxOid] == nil, "BUG629 Case2f: ItemProperties safely released (0 leak)")
        check((updateCalls[mockBoxOid] or 0) >= 1, "BUG629 Case2g: Parent slot refreshed immediately")

        -- Subsequent read hits SubContCountCache with 0 new registrations
        local cntCached = ContainerWindow.GetSubContainerItemCount(mockBoxOid, WindowData.ObjectInfo[mockBoxOid], mockParentCid, false)
        check(cntCached == 1 and regNet == 0, "BUG629 Case2h: Subsequent redraw reads SubContCountCache with 0 registrations")

        -- Case 3: Unknown objectType gift bag confirmed dynamically via OnItemOplArrived -> orange border + count 1
        local fullGiftProps = {
            PropertiesTids = { 1042971, 1073841 },
            PropertiesList = { jpGiftBagW, W("内容: 1/125, 重量: 3") }, -- loc-skip:opl-match
        }
        ContainerWindow.OnItemOplArrived(mockGiftOid, fullGiftProps)
        check(ContainerWindow.ConfirmedSubContainers[mockGiftOid] ~= nil, "BUG629 Case3a: Unknown objType added to ConfirmedSubContainers")
        check(ContainerWindow.SubContCountCache[mockGiftOid] and ContainerWindow.SubContCountCache[mockGiftOid].count == 1, "BUG629 Case3b: Unknown objType cached with count=1")
        check(ContainerWindow.ClassifyItemVisualCategory(WindowData.ObjectInfo[mockGiftOid], mockGiftOid) == "container", "BUG629 Case3c: Unknown objType now classifies as container (orange border)")
        check((updateCalls[mockGiftOid] or 0) >= 1, "BUG629 Case3d: Parent slot refreshed for unknown gift bag")
    end)

    -- [BUG-630] Case 4a/4b/4c: Silent OPL Probe normal completion, 0ms user-hover yield & auto-resume, timeout/close cleanup
    local mockBag630  = 99963001
    local mockBag630b = 99963002
    local origSilentId      = ItemProperties and ItemProperties._SilentOplProbeId
    local origCurHover      = WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover
    local origCurType       = WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentType
    local origWorldObj      = WindowData and WindowData.ItemProperties and WindowData.ItemProperties.WorldObject
    local origWorldFlag     = ItemProperties and ItemProperties._IsWorldHoverTooltip
    local origCurItemData   = ItemProperties and ItemProperties.CurrentItemData
    local origSlot0         = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[0]
    local origWinSetShow    = WindowSetShowing
    local origWinGetShow    = WindowGetShowing
    local origDoesWinExist  = DoesWindowNameExist
    local origSilentQ       = ContainerWindow.SilentSubContQueue
    local origSilentHead    = ContainerWindow.SilentSubContHead
    local origSilentQueued  = ContainerWindow.SilentSubContQueued
    local origSilentAct     = ContainerWindow.SilentSubContActive
    local origNextSilentAt  = ContainerWindow._NextSilentProbeAt
    local origObj630        = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[mockBag630]
    local origObj630b       = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[mockBag630b]
    local origLoc630        = ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[mockBag630]
    local origLoc630b       = ContainerWindow.ItemLocationMap and ContainerWindow.ItemLocationMap[mockBag630b]

    local ok630, err630 = pcall(function()
        if not (ItemProperties and ItemProperties.StartSilentOplProbe and ItemProperties.UpdateItemPropertiesData) then
            failures[#failures + 1] = "BUG630 API missing on ItemProperties"
            return
        end
        local ipShownCount = 0
        local ipVisible    = false
        WindowSetShowing = function(wName, show)
            if wName == "ItemProperties" then
                ipVisible = (show == true)
                if show == true then ipShownCount = ipShownCount + 1 end
            elseif origWinSetShow then
                origWinSetShow(wName, show)
            end
        end
        WindowGetShowing = function(wName)
            if wName == "ItemProperties" then return ipVisible end
            return origWinGetShow and origWinGetShow(wName) or false
        end
        DoesWindowNameExist = function(wName)
            if wName == "ItemProperties" or wName == ("ContainerWindow_" .. mockParentCid) then return true end
            return origDoesWinExist and origDoesWinExist(wName) or false
        end

        ContainerWindow.OpenContainers[mockParentCid]  = { isSecureTest = true }
        ContainerWindow.RegisteredItems[mockParentCid] = { [mockBag630] = true, [mockBag630b] = true }
        ContainerWindow.ItemLocationMap[mockBag630]    = { containerId = mockParentCid }
        ContainerWindow.ItemLocationMap[mockBag630b]   = { containerId = mockParentCid }
        WindowData.ObjectInfo[mockBag630]  = { objectId = mockBag630, objectType = 3701, name = L"bag", quantity = 1 }
        WindowData.ObjectInfo[mockBag630b] = { objectId = mockBag630b, objectType = 2474, name = L"wooden box", quantity = 1 }
        ContainerWindow.SetSubContCountCacheEntry(mockBag630, nil)
        ContainerWindow.SetSubContCountCacheEntry(mockBag630b, nil)
        ContainerWindow.SilentSubContQueue  = {}
        ContainerWindow.SilentSubContHead   = 1
        ContainerWindow.SilentSubContQueued = {}
        ContainerWindow.SilentSubContActive = nil
        ContainerWindow._NextSilentProbeAt  = 0

        -- Idle non-hover state
        ItemProperties._SilentOplProbeId       = nil
        ItemProperties._IsWorldHoverTooltip    = false
        ItemProperties.CurrentItemData         = ItemProperties._WorldHoverItemData
        WindowData.ItemProperties.WorldObject  = false
        WindowData.ItemProperties.CurrentHover = 0
        WindowData.ItemProperties.CurrentType  = WindowData.ItemProperties.TYPE_NONE

        -- Case 4a: Normal silent probe completion (tooltip never shown, count=13 cached, CurrentHover restored to 0)
        check(ContainerWindow.EnqueueSilentSubContProbe(mockBag630, mockParentCid, 0) == true, "BUG630 Case4a1: Enqueue silent probe")
        ContainerWindow.ProcessSilentSubContProbeQueue(100.0)
        check(ItemProperties._SilentOplProbeId == mockBag630 and WindowData.ItemProperties.CurrentHover == mockBag630, "BUG630 Case4a2: StartSilentOplProbe active")
        WindowData.ItemProperties[0] = {
            PropertiesTids = { 1023701, 1072225, 1073841 },
            PropertiesList = { L"bag", W("重量: 20 ストーン"), W("内容: 13/125, 重量: 16") }, -- loc-skip:opl-match
        }
        ItemProperties.UpdateItemPropertiesData(true)
        check(ipShownCount == 0, "BUG630 Case4a3: ItemProperties tooltip never shown during silent probe")
        check(ContainerWindow.SubContCountCache[mockBag630] and ContainerWindow.SubContCountCache[mockBag630].count == 13, "BUG630 Case4a4: SubContCountCache populated with 13")
        check(WindowData.ItemProperties.CurrentHover == 0 and ItemProperties._SilentOplProbeId == nil, "BUG630 Case4a5: CurrentHover restored to 0")

        -- Case 4b: User hover yields silent probe immediately at 0ms & auto-resumes after ClearMouseOverItem
        check(ContainerWindow.EnqueueSilentSubContProbe(mockBag630b, mockParentCid, 0) == true, "BUG630 Case4b1: Enqueue 2nd silent probe")
        ContainerWindow.ProcessSilentSubContProbeQueue(100.10)
        check(ItemProperties._SilentOplProbeId == mockBag630b, "BUG630 Case4b2: 2nd probe active")
        ItemProperties.SetActiveItem({ itemId = 777777, itemType = WindowData.ItemProperties.TYPE_ITEM })
        check(ItemProperties._SilentOplProbeId == nil and WindowData.ItemProperties.CurrentHover == 777777, "BUG630 Case4b3: SetActiveItem yields probe at 0ms")
        ContainerWindow.ProcessSilentSubContProbeQueue(100.15)
        check(ContainerWindow.SilentSubContActive == nil and ContainerWindow.SilentSubContQueued[mockBag630b] == true, "BUG630 Case4b4: Interrupted probe re-queued while user hovers")
        ItemProperties.ClearMouseOverItem()
        ContainerWindow.ProcessSilentSubContProbeQueue(100.25)
        check(ItemProperties._SilentOplProbeId == mockBag630b and ContainerWindow.SilentSubContActive and ContainerWindow.SilentSubContActive.oid == mockBag630b, "BUG630 Case4b5: Probe auto-resumes after ClearMouseOverItem")

        -- Case 4c: Timeout & parent container close cleanly restores CurrentHover=0 with zero leak
        ContainerWindow.ProcessSilentSubContProbeQueue(101.00)
        check(WindowData.ItemProperties.CurrentHover == 0 and ItemProperties._SilentOplProbeId == nil, "BUG630 Case4c1: Timeout restores CurrentHover=0")
        ContainerWindow.ProcessSilentSubContProbeQueue(101.10)
        check(ContainerWindow.SilentSubContActive and ContainerWindow.SilentSubContActive.oid == mockBag630b, "BUG630 Case4c2: Retry started")
        ContainerWindow.CancelSilentSubContProbesForContainer(mockParentCid)
        check(ContainerWindow.SilentSubContActive == nil and WindowData.ItemProperties.CurrentHover == 0 and ItemProperties._SilentOplProbeId == nil, "BUG630 Case4c3: Parent close cancels active probe & restores CurrentHover=0")
    end)

    WindowSetShowing                 = origWinSetShow
    WindowGetShowing                 = origWinGetShow
    DoesWindowNameExist              = origDoesWinExist
    ContainerWindow.SilentSubContQueue  = origSilentQ
    ContainerWindow.SilentSubContHead   = origSilentHead
    ContainerWindow.SilentSubContQueued = origSilentQueued
    ContainerWindow.SilentSubContActive = origSilentAct
    ContainerWindow._NextSilentProbeAt  = origNextSilentAt
    if ItemProperties then
        ItemProperties._SilentOplProbeId    = origSilentId
        ItemProperties._IsWorldHoverTooltip = origWorldFlag
        ItemProperties.CurrentItemData      = origCurItemData
    end
    if WindowData and WindowData.ItemProperties then
        WindowData.ItemProperties.CurrentHover = origCurHover
        WindowData.ItemProperties.CurrentType  = origCurType
        WindowData.ItemProperties.WorldObject  = origWorldObj
        WindowData.ItemProperties[0]           = origSlot0
    end
    if WindowData and WindowData.ObjectInfo then
        WindowData.ObjectInfo[mockBag630]  = origObj630
        WindowData.ObjectInfo[mockBag630b] = origObj630b
    end
    if ContainerWindow.ItemLocationMap then
        ContainerWindow.ItemLocationMap[mockBag630]  = origLoc630
        ContainerWindow.ItemLocationMap[mockBag630b] = origLoc630b
    end
    ContainerWindow.SetSubContCountCacheEntry(mockBag630, nil)
    ContainerWindow.SetSubContCountCacheEntry(mockBag630b, nil)
    if ContainerWindow.ConfirmedSubContainers then
        ContainerWindow.ConfirmedSubContainers[mockBag630]  = nil
        ContainerWindow.ConfirmedSubContainers[mockBag630b] = nil
    end
    if not ok630 then
        failures[#failures + 1] = "BUG630 runtime error: " .. tostring(err630)
    end

    RegisterWindowData           = origRegFn
    UnregisterWindowData         = origUnregFn
    ContainerWindow.UpdateObject = origUpdateObjFn
    if ContainerWindow.OpenContainers then ContainerWindow.OpenContainers[mockParentCid] = origOpenParent end
    if ContainerWindow.RegisteredItems then ContainerWindow.RegisteredItems[mockParentCid] = origRegParent end
    if ContainerWindow.ItemLocationMap then
        ContainerWindow.ItemLocationMap[mockBoxOid]  = origLocBox
        ContainerWindow.ItemLocationMap[mockGiftOid] = origLocGift
    end
    if WindowData and WindowData.ObjectInfo then
        WindowData.ObjectInfo[mockBoxOid]  = origObjBox
        WindowData.ObjectInfo[mockGiftOid] = origObjGift
    end
    if WindowData and WindowData.ItemProperties then
        WindowData.ItemProperties[mockBoxOid]  = origPropsBox
        WindowData.ItemProperties[mockGiftOid] = origPropsGift
    end
    ContainerWindow.SetSubContCountCacheEntry(mockBoxOid, nil)
    ContainerWindow.SetSubContCountCacheEntry(mockGiftOid, nil)
    if ContainerWindow.ConfirmedSubContainers then
        ContainerWindow.ConfirmedSubContainers[mockBoxOid]  = nil
        ContainerWindow.ConfirmedSubContainers[mockGiftOid] = nil
    end
    if ContainerWindow.PendingSubContProps then
        ContainerWindow.PendingSubContProps[mockBoxOid]  = nil
        ContainerWindow.PendingSubContProps[mockGiftOid] = nil
    end
    if not ok629 then
        failures[#failures + 1] = "BUG629 runtime error: " .. tostring(err629)
    end

    return (#failures == 0), failures
end
