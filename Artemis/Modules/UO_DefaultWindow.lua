----------------------------------------------------------------
-- Global Variables
----------------------------------------------------------------

UO_DefaultWindow = {}

----------------------------------------------------------------
-- Local Variables
----------------------------------------------------------------

UO_DefaultWindow.WindowDestroyQueue = {}

----------------------------------------------------------------
-- MainMenuWindow Functions
----------------------------------------------------------------


-- OnInitialize Handler
function UO_DefaultWindow.Initialize()
	WindowSetAlpha(SystemData.ActiveWindow.name.."_UO_DefaultWindowBackground", 0.8);
end

Interface = Interface or {}
Interface.OnCloseCallBack = Interface.OnCloseCallBack or {}
Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}

function UO_DefaultWindow.CloseDialog()
	local activeDialog = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog()
	if not activeDialog then return end
	
	if ContainerWindow then
		-- Prevent right-click looting an item (OnRButtonDown) from closing the container on OnRButtonUp if the slot disappears under cursor
		if activeDialog and string.find(activeDialog, "^ContainerWindow_") then
			local activeWin = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or ""
			if activeWin ~= (activeDialog .. "Chrome_UO_WindowCloseButton") then
				local now = Interface and Interface.TimeSinceLogin or 0
				local lastRClick = ContainerWindow.LastItemRightClickTime or -10
				if (now - lastRClick) >= 0 and (now - lastRClick) < 0.28 then
					return
				end
			end
		end

		local id = WindowGetId(activeDialog)
		if id and id ~= 0 and ((ContainerWindow.IsPlayerPrimaryBackpack and ContainerWindow.IsPlayerPrimaryBackpack(id)) or (ContainerWindow.PlayerBackpack and ContainerWindow.PlayerBackpack ~= 0 and id == ContainerWindow.PlayerBackpack)) then
			if ContainerWindow.PendingReopen then
				ContainerWindow.PendingReopen[id] = nil
			end
			if ContainerWindow.SetBackpackOpenState then
				ContainerWindow.SetBackpackOpenState(false)
			else
				Interface.BackpackOpen = false
				Interface.SaveBoolean( "BackpackOpen", Interface.BackpackOpen )
			end
		end
	end
	
	--If the On Close Callback is not nil that means the window has a call back function they want to run before
	--the window closes
	if( Interface.OnCloseCallBack and Interface.OnCloseCallBack[activeDialog] ~= nil) then
		local cb = Interface.OnCloseCallBack[activeDialog]
		Interface.OnCloseCallBack[activeDialog] = nil
		cb()
	end
	
	if DoesWindowNameExist( activeDialog ) then
		if( Interface.DestroyWindowOnClose and Interface.DestroyWindowOnClose[activeDialog] ~= nil ) then
			Interface.DestroyWindowOnClose[activeDialog] = nil
			DestroyWindow(activeDialog)
		else
			WindowSetShowing(activeDialog, false)
		end
		if DoesWindowNameExist( activeDialog.."Chrome_UO_WindowCloseButton" ) then 
			ButtonSetPressedFlag(activeDialog.."Chrome_UO_WindowCloseButton", false)
		end
	else
		if Interface.DestroyWindowOnClose then
			Interface.DestroyWindowOnClose[activeDialog] = nil
		end
	end
end

function UO_DefaultWindow.CloseTooltip()
	Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1052061))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip( Tooltips.ANCHOR_WINDOW_TOP )
end

function UO_DefaultWindow.CloseParent()
    WindowSetShowing(WindowGetParent(SystemData.ActiveWindow.name), false)
end
