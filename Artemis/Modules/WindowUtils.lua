----------------------------------------------------------------
-- WindowUtil Global Variables (Artemis Priority Override)
-- File: Modules/WindowUtils.lua
----------------------------------------------------------------
local _prevOpenWindows = (WindowUtils and WindowUtils.openWindows) or {}
local _prevTrackSize   = (WindowUtils and WindowUtils.trackSize) or {}
WindowUtils = {}


WindowUtils.resizing = false
WindowUtils.resizeWindow = nil
WindowUtils.resizeAnchor = ""
WindowUtils.resizeEndCallback = nil
WindowUtils.resizeMin = { x=0, y=0 }

WindowUtils.DRAG_PICKUP_TIME = 3 -- 3 Seconds
WindowUtils.DRAG_DISTANCE = 5 -- 5 Pixels
WindowUtils.dragging = false
WindowUtils.dragCallback = nil
WindowUtils.dragData = nil
WindowUtils.dragTime = 0
WindowUtils.dragX = nil
WindowUtils.dragY = nil

WindowUtils.openWindows = _prevOpenWindows
WindowUtils.trackSize = _prevTrackSize

WindowUtils.FONT_DEFAULT_TEXT_LINESPACING = 20
WindowUtils.FONT_DEFAULT_SUB_HEADING_LINESPACING = 22

----------------------------------------------------------------
-- WindowUtil Functions
----------------------------------------------------------------
function WindowUtils.Initialize()
	-- Create the Util Windows	
	CreateWindow( "ResizingWindowFrame", false )	
	WindowRegisterEventHandler( "ResizingWindowFrame", SystemData.Events.L_BUTTON_UP_PROCESSED, "WindowUtils.OnLButtonUp")
end

function WindowUtils.Update( timePassed )

	-- Update the resize frame
	if( WindowUtils.resizing ) then
		local x, y = WindowGetDimensions( "ResizingWindowFrame" )
		local resize = false;
		
		if( x < WindowUtils.resizeMin.x  ) then
			x = WindowUtils.resizeMin.x
			resize = true
		end
		if( y < WindowUtils.resizeMin.y ) then
			y = WindowUtils.resizeMin.y
			resize = true
		end
		
		
		if( resize ) then
			--Debug.PrintToDebugConsole(L"Resizing: "..x..L", "..y )
			WindowSetDimensions( "ResizingWindowFrame", x, y )
		end
    elseif( WindowUtils.dragging ) then
        WindowUtils.dragTime = WindowUtils.dragTime - timePassed
			
		local mouseDistanceX = math.abs(WindowUtils.dragX - SystemData.MousePosition.x)
		local mouseDistanceY = math.abs(WindowUtils.dragY - SystemData.MousePosition.y)
		if( WindowUtils.dragTime <= 0 or mouseDistanceX > WindowUtils.DRAG_DISTANCE or mouseDistanceY > WindowUtils.DRAG_DISTANCE ) then        
            WindowUtils.dragCallback(WindowUtils.dragData)
            WindowUtils.dragging = false
        end
	end
	
	SnapUtils.SnapUpdate(timePassed)
end

function WindowUtils.BeginResize( windowName, anchorCorner, minX, minY, lockRatio, endCallback )
    --Debug.Print("WindowUtils.BeginResize: "..tostring(windowName)..", "..tostring(anchorCorner)..", "..tostring(minX)..", "..tostring(minY)..", "..tostring(lockRatio)..", "..tostring(endCallback) )
    if ( Artemis and Artemis.UILock ) then
        return
    end
    if ( WindowUtils.resizing ) then
        return
    end

    -- Anchor the resizing frame to the window
    local scale = WindowGetScale(windowName)
    local width, height = WindowGetDimensions( windowName )
    
    WindowSetDimensions( "ResizingWindowFrame", width, height )
    WindowSetScale("ResizingWindowFrame", scale)
    
    WindowAddAnchor( "ResizingWindowFrame", anchorCorner, windowName, anchorCorner, 0, 0 )
    WindowSetResizing( "ResizingWindowFrame", true, anchorCorner, lockRatio );    
    WindowSetShowing( "ResizingWindowFrame", true )    
    
    WindowUtils.resizing = true
    WindowUtils.resizeWindow = windowName
    WindowUtils.resizeAnchor = anchorCorner
    WindowUtils.resizeMin.x = minX
    WindowUtils.resizeMin.y = minY    
    WindowUtils.resizeEndCallback = endCallback
	--Debug.PrintToDebugConsole(L"BeginResize: "..minX..L", "..minY )
end 

function WindowUtils.BeginDrag( callback, data )
    WindowUtils.dragging = true
    WindowUtils.dragCallback = callback
    WindowUtils.dragData = data
    WindowUtils.dragTime = WindowUtils.DRAG_PICKUP_TIME
    WindowUtils.dragX = SystemData.MousePosition.x
    WindowUtils.dragY = SystemData.MousePosition.y
end

function WindowUtils.EndDrag( )
	WindowUtils.dragging = false
end

function WindowUtils.OnLButtonUp( flags, x, y )

	-- End the resize
	if( WindowUtils.resizing ) then
        if ( not WindowUtils.resizing ) then
            return
        end

        local width, height = WindowGetDimensions( "ResizingWindowFrame" )
        local posX, posY = WindowGetScreenPosition( "ResizingWindowFrame"  )
        local scale      = WindowGetScale( WindowUtils.resizeWindow )
          
        -- Detatch and Hide the Resizing Frame  
        WindowSetResizing( "ResizingWindowFrame", false, "", false );
        WindowClearAnchors( "ResizingWindowFrame" )
        WindowSetShowing( "ResizingWindowFrame", false )    
         
        -- Assign the settings to the new window
        WindowSetDimensions( WindowUtils.resizeWindow, width, height )      
                
        if( WindowUtils.resizeEndCallback ~= nil ) then        	
            WindowUtils.resizeEndCallback(WindowUtils.resizeWindow)
            WindowUtils.resizeEndCallback = nil
        end
        
        -- Clear the Resizing Data
        WindowUtils.resizing = false
        WindowUtils.resizeWindow = nil
        WindowUtils.resizeAnchor = nil        
    elseif( WindowUtils.dragging ) then
        WindowUtils.dragging = false
	end
end

function WindowUtils.GetTopmostDialog(wndName)
	if( wndName == nil ) or (wndName == "") then 
		--Debug.Print("WindowUtils.GetTopmostDialog: Active dialog is nil or empty!") 
        return 
    end
	local parent = wndName
	local wnd = wndName
	repeat
		wnd = parent
		parent = WindowGetParent(wnd)
		if( parent == nil or parent == "" or parent == wnd ) then
		    --Debug.Print("WindowUtils.GetTopmostDialog: someone's parent is nil or empty!") 
		    return wnd
		end
	until (parent == "Root") 
	
    return wnd
end

function WindowUtils.GetActiveDialog()
	return WindowUtils.GetTopmostDialog(SystemData.ActiveWindow.name)
end

function WindowUtils.SetActiveDialogTitle(title)
	if( WindowUtils.GetActiveDialog() == nil ) then
		--Debug.Print("WindowUtils.SetActiveDialogTitle: Active dialog is nil!")
		return
	end

	WindowUtils.SetWindowTitle(WindowUtils.GetActiveDialog(),title)
end

function WindowUtils.SetWindowTitle(window,title)
    --Debug.Print("WindowUtils.SetWindowTitle: "..tostring(window).." title: "..tostring(title))
    
	if not title or not window  or title == "" then
		return
	end

	title = wstring.upper(title)
	

	-- *** TESTING
	if type(title) ~= "wstring" then
		--Debug.Print("*** ERROR: window title is of type " .. type(title))
	end
	-- *** END TESTING
	
	if type(title) == "string" then
	    title = StringToWString(title)	
	end	
	
	
	--local label = window.."Chrome_UO_TitleBar_WindowTitle"
	--LabelSetText(label, title)
	WindowUtils.FitTextToLabel(window, title, true)
end

function WindowUtils.RetrieveWindowSettings()
	-- update the positions for any window thats currently open
	for window, type in pairs(WindowUtils.openWindows) do
		WindowUtils.RestoreWindowPosition(window, false)
	end
end

function WindowUtils.ForceResetWindowPositions()
	-- update the positions for any window thats currently open
	for window, type in pairs(WindowUtils.openWindows) do		
		WindowUtils.ForceResetWindowPosition(window)		
	end
end

function WindowUtils.SendWindowSettings()
	-- [BUG-403] Suppress early pre-init coordinate flush before LayoutTemplates.EnsureInitialCharacterProfile() runs
	local initDone = (not Artemis or not Artemis.LayoutTemplates) or (Artemis.LayoutTemplates._InitialProfileCheckedThisBoot == true)
	if not initDone and not (Interface and Interface.IsShuttingDown) then
		return
	end
	-- save the positions for any window thats currently open
	for window, type in pairs(WindowUtils.openWindows) do
		WindowUtils.SaveWindowPosition(window, false)
	end
	if Hotbar and Hotbar.SaveAllHotbarPositions then
		pcall(Hotbar.SaveAllHotbarPositions)
	end
	if ChatWindow and ChatWindow.SaveSettings then
		pcall(ChatWindow.SaveSettings)
	end
end

function WindowUtils.CanRestorePosition(window)
	local result = false
	
	for i, windowName in pairs(SystemData.Settings.Interface.WindowPositions.Names) do
		if( window == windowName ) then
			result = true
			break
		end
	end
	
	return result
end

function WindowUtils.RestoreWindowPosition(window, trackSize, alias, ignoreBounds)	
	local windowPositions = SystemData.Settings.Interface.WindowPositions
	local index = nil
	if Artemis and Artemis.UILock then
		ignoreBounds = true
	end

	--if no explicit alias, then use actual window name:
	if not alias then
		alias = window
	end

	if alias == "LEGACY_Runebook_GUMP" or alias == "RUNEBOOK_GUMP"
		or string.find(tostring(window or ""), "^LEGACY_Runebook_GUMP")
		or string.find(tostring(window or ""), "^RUNEBOOK_GUMP") then
		if window and DoesWindowNameExist(window) then
			WindowSetAlpha(window, 0.0)
			WindowSetFontAlpha(window, 0.0)
			if DoesWindowNameExist(window .. "Book") then
				WindowSetShowing(window .. "Book", false)
			end
			if DoesWindowNameExist(window .. "Chrome") then
				WindowSetShowing(window .. "Chrome", false)
			end
			WindowClearAnchors(window)
			WindowAddAnchor(window, "topleft", "Root", "topleft", -5000, -5000)
			WindowSetShowing(window, false)
		end
		return
	end
	
	for i, windowName in pairs(SystemData.Settings.Interface.WindowPositions.Names) do
		if( alias == windowName ) then
			index = i
			break
		end
	end
	
	if( index ~= nil ) then		
		local x = SystemData.Settings.Interface.WindowPositions.WindowPosX[index]
		local y = SystemData.Settings.Interface.WindowPositions.WindowPosY[index]
		
		-- make sure this window is on screen!
	    local winWidth, winHeight = WindowGetDimensions(window)
	    local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1
	    local screenX = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x) or 0
	    local screenY = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y) or 0
	    local resy = screenY / scale
	    local resx = screenX / scale
		
		if not ignoreBounds and resx > 0 and resy > 0 then
			if Artemis and Artemis.ClampToScreen == true then
				if( x < 0 ) then
					x = 0
				elseif( x + winWidth > resx ) then
					x = math.max(0, resx - winWidth)
				end
				if( y < 0 ) then
					y = 0
				elseif( y + winHeight > resy ) then
					y = math.max(0, resy - winHeight)
				end
			else
				local minGrab = 48
				if( x + winWidth < minGrab ) then
					x = minGrab - winWidth
				elseif( x > resx - minGrab ) then
					x = resx - minGrab
				end
				if( y + winHeight < minGrab ) then
					y = minGrab - winHeight
				elseif( y > resy - minGrab ) then
					y = resy - minGrab
				end
			end
		end
		if( x ~= nil and y ~= nil ) then			
			WindowClearAnchors(window)
			WindowAddAnchor(window, "topleft","Root" , "topleft", x, y)	
		end
		
		if( trackSize == true ) then
			local width = SystemData.Settings.Interface.WindowPositions.WindowWidth[index]
			local height = SystemData.Settings.Interface.WindowPositions.WindowHeight[index]
			if( width ~= nil and height ~= nil and width ~= 0 and height ~= 0 ) then
				WindowSetDimensions(window,width,height)
			end
		end
	end
		
	WindowUtils.openWindows[alias] = true
	WindowUtils.trackSize[alias] = trackSize
end

function WindowUtils.ForceResetWindowPosition(window)
	local index = nil		
	for i, windowName in pairs(SystemData.Settings.Interface.WindowPositions.Names) do		
		if( window == windowName ) then			
			index = i
			break
		end
	end
	
	if( index ~= nil ) then		
		local x = 10
		local y = 10
		if( x ~= nil and y ~= nil ) then			
			WindowClearAnchors(window)
			WindowAddAnchor(window, "topleft","Root" , "topleft", x, y)				
		end
	end
end

function WindowUtils.SaveWindowPosition(window, closing, alias)	
	--if no explicit alias, then use actual window name:
	if not alias then
		alias = window
	end
	if not window or not alias or type(alias) ~= "string" then
		return
	end
	if alias == "LEGACY_Runebook_GUMP" or alias == "RUNEBOOK_GUMP" then
		WindowUtils.openWindows[alias] = nil
		WindowUtils.trackSize[alias] = nil
		return
	end
	if not DoesWindowNameExist(window) then
		if closing == true or closing == nil then
			WindowUtils.openWindows[alias] = nil
			WindowUtils.trackSize[alias] = nil
		end
		return
	end

	if string.find(alias, "^Hotbar%d+$") then
		if Hotbar and Hotbar.SaveHotbarPosition then
			Hotbar.SaveHotbarPosition(window, closing == true)
		end
		return
	end

	-- always save the position if its in the list
	if( WindowUtils.openWindows[alias] == true) then
		if Artemis and Artemis.UILock and not Artemis._AllowPositionSaveDuringLock then
			if( closing == true or closing == nil ) then
				WindowUtils.openWindows[alias] = nil
				WindowUtils.trackSize[alias] = nil
			end
			return
		end
		--Debug.Print("saving " .. alias)
		local x, y = WindowGetScreenPosition(window)
		local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1
		x = math.floor( (tonumber(x) or 0) / scale + 0.5 )
		y = math.floor( (tonumber(y) or 0) / scale + 0.5 )
        
		local width, height = WindowGetDimensions(window)
		width  = math.floor( (tonumber(width) or 0) + 0.5 )
		height = math.floor( (tonumber(height) or 0) + 0.5 )
		local windowPositions = SystemData.Settings.Interface.WindowPositions
		
		local index = nil
		for i, windowName in pairs(windowPositions.Names) do
			if( alias == windowName ) then
				index = i
				break
			end
		end
		
		-- if it doesnt exist yet then add it
		if( index == nil ) then
			index = table.getn(windowPositions.Names) + 1
			windowPositions.Names[index] = alias
		end	
		
		windowPositions.WindowPosX[index] = x
		windowPositions.WindowPosY[index] = y
		
		if (string.find(window, "Hotbar")) then
			local closed = Interface.LoadBoolean( window.. "Closed",false )
			if (closed) then
				width = tonumber(Interface.LoadNumber( window .. "SizeW", width )) or width
				height = tonumber(Interface.LoadNumber( window .. "SizeH", height )) or height
			end
		end
		
		if( WindowUtils.trackSize[alias] == true ) then
			windowPositions.WindowWidth[index] = width
			windowPositions.WindowHeight[index] = height
		else
			windowPositions.WindowWidth[index] = 0
			windowPositions.WindowHeight[index] = 0
		end
		
		-- the closing bool is true by default
		if( closing == true or closing == nil ) then
			WindowUtils.openWindows[alias] = nil
			WindowUtils.trackSize[alias] = nil
		end
	end
end

function WindowUtils.ClearWindowPosition(window)	
	local windowPositions = SystemData.Settings.Interface.WindowPositions

	local index = nil
	for i, windowName in pairs(windowPositions.Names) do
		if( window == windowName ) then
			index = i
			break
		end
	end	
	
	if( index ~= nil ) then
		-- shift all the elements up
		local lastElement = table.getn(windowPositions.Names)
		for index2 = index + 1, lastElement do
			local previous = index2 - 1
			windowPositions.Names[previous] = windowPositions.Names[index2]
			windowPositions.WindowWidth[previous] = windowPositions.WindowWidth[index2]
			windowPositions.WindowHeight[previous] = windowPositions.WindowHeight[index2]
			windowPositions.WindowWidth[previous] = windowPositions.WindowWidth[index2]
			windowPositions.WindowHeight[previous] = windowPositions.WindowHeight[index2]
		end
		windowPositions.Names[lastElement] = nil
		windowPositions.WindowWidth[lastElement] = nil
		windowPositions.WindowHeight[lastElement] = nil
		windowPositions.WindowWidth[lastElement] = nil
		windowPositions.WindowHeight[lastElement] = nil		
	end
	
	WindowUtils.openWindows[window] = nil
	WindowUtils.trackSize[window] = nil
end

-- replaces HTML markup tags where possible
--   and strips out all others
-- 
-- str is  of type wstring
--
-- Current substitutions are:
--   <BR>  -->  single carriage return
--   <P>  -->  double carriage return
--   <center>-----</center>  -->  deleted 
--   anything else between < >  -->  deleted 
--
-- NOTE: LuaPlus has some bugginess with wstring routines, e.g. gsub returning
--    the string as ASCII instead of unicode, particularly if the return string is empty
--
function WindowUtils.translateMarkup(str)

	--gsub function doesn't work on empty source strings.
	if(not str or str == L"" or str == "") then 
		return L""
	end	
	str = wstring.gsub(str, L"<[Bb][Rr]%s*/?>", L"\n")
	if str == L"" or str == "" then 
		return L""
	end	
	str = wstring.gsub(str, L"<[Pp]%s*/?>", L"\n\n")
	if str == L"" or str == "" then 
		return L""
	end	
	str = wstring.gsub(str, L"<center>-----</center>", L"\n\n")
--	str = wstring.gsub(str, L"<center>-----</center>", L"\n     ___________________\n")
	if str == L"" or str == "" then 
		return L""
	end	
	
	str = WindowUtils.translateLinkTag(str)
	
	str = wstring.gsub(str, L"<.->", L"")

	if str == L"" or str == "" then 
		return L""
	end	

	-- *** NOTE: this is the correct replaced of the above line once wstring.gsub works with captures. 
	--   For now we use KLUDGE2a and KLUDGE2b
	--[[
	str = wstring.gsub(str, L"<(.-)>", function(tag) 
											if wstring.sub(tag,1,4) == L"LINK" then 
												return  L"<"..tag..L">"
											else
												return  L""
											end
										end
						)
	--]]
	
	-- *** KLUDGE2b - because the above gsub isn't properly returning any value other than ""
	-- we used KLUDGE2a in translateLinkTag to surrounded the LINK tag with {}.  So here we change it back
	--
	local KLUDGED_LINK_TAG = L"{LINK(.-)}"
	
	local linkBody = wstring.match(str, KLUDGED_LINK_TAG)
	if type(linkBody) == "wstring" then
		str = wstring.gsub(str, KLUDGED_LINK_TAG, L"<LINK"..linkBody..L">" )
		--Debug.Print(str)
	end
	-- END KLUDGE2b
	
	if str == "" then 
		return L""
	end	
	
	return str 
end


-- WindowUtils.translateLinkTag
--   Translates our legacy code link tag to the KR link tag
--
-- the legacy client uses something like <A HREF="some url">text</A> for it's link tag 
--
-- our new style of link tags is currently NEW_LINK_TAG = L"<LINK=%1,%2>", but
-- in the future it may change to L"<LINK data=\"%1\" text=\"%2\" />"
--
function WindowUtils.translateLinkTag(str)

	local LEGACY_LINK_TAG = L"<[Aa]%s+[Hh][Rr][Ee][Ff]%s*=%s*\"(.-)\">(.-)</[Aa]>"
	
	-- *** KLUDGE - wstring.gsub is not setting the captures corrrectly, so I'm extracting the captures
	--  with  wstring.match and manually inserting them into NEW_LINK_TAG
	--
	local dataCapture, textCapture = wstring.match(str, LEGACY_LINK_TAG)
	if type(dataCapture) ~= "wstring" or type(textCapture) ~= "wstring" then
		return str
	end

	-- *** KLUDGE2a - because we do a final wstring.gsub(str, L"<.->", L"") and using a function as the
	-- third argument isn't working, we use {} instead of <> to surroudn the link tag and change them later
	--local NEW_LINK_TAG = L"{LINK data=\""..dataCapture..L"\" text=\""..textCapture..L"\" /}"
	local NEW_LINK_TAG = L"{LINK="..dataCapture..L","..textCapture..L"}"
	-- END KLUDGE2a
	
	-- END KLUDGE
	
	str = wstring.gsub(str, LEGACY_LINK_TAG, NEW_LINK_TAG)
	if str == "" then 
		return L""
	end	
	
	return str 
end



-- Add commas to a number : i.e. 1000000 becomes 1,000,000
--
-- str needs to be a wstring 
-- returns a wstring
-- 
function WindowUtils.AddCommasToNumber (str)
  local str2 = tostring(tonumber(str))
  local formatted = str2
  local k
  while true do  
    formatted, k = string.gsub(formatted, "^(-?%d+)(%d%d%d)", '%1,%2')
    if (k==0) then
      break
    end
  end
  return (StringToWString(formatted))
end


-- currently only handles the case of http links bringing up the web browser but
--	 we could add other generic cases, e.g. opening a help gump or a generic gump or whatever
--
-- linkParam is of type wstring
--
function WindowUtils.ProcessLink( linkParam )
	
    if( wstring.sub(linkParam, 1, 4) == L"http" ) then
       local url = WStringToString( linkParam )
       OpenWebBrowser( url)
    else
		--Debug.PrintToDebugConsole(L"WindowUtils.ProcessLink: Link type not known for "..linkParam )
    end
    
end

-- Note that if you are dynamically adding elements to the ScrollWindow, you should be done adding elements and have 
-- called ScrollWindowUpdateScrollRect before using this function
--
function WindowUtils.ScrollToElementInScrollWindow( element, scrollWindow, scrollChild )

	if (not DoesWindowNameExist(element)) or (not DoesWindowNameExist(scrollChild)) then
		--Debug.Print("WindowUtils.GotoElementInScrollChild: Window does not exist!")
		return
	end
	
	local elementX,elementY = WindowGetScreenPosition(element)
	local parentX,parentY = WindowGetScreenPosition(scrollChild)
	local dontCare, maxOffset = WindowGetDimensions(scrollChild)
	local scrollOffset = elementY - parentY
	
	-- sanity checks
	if( scrollOffset < 0 ) then
	    scrollOffset = 0
	end
	if( scrollOffset > maxOffset ) then
	    scrollOffset = maxOffset
	end
	
	ScrollWindowSetOffset(scrollWindow, scrollOffset)
end

-- Note that if you are dynamically adding elements to the ScrollWindow, you should be done adding elements and have 
-- called HorizontalScrollWindowUpdateScrollRect before using this function
--
function WindowUtils.ScrollToElementInHorizontalScrollWindow( element, scrollWindow, scrollChild )

	if (not DoesWindowNameExist(element)) or (not DoesWindowNameExist(scrollChild)) then
		--Debug.Print("WindowUtils.GotoElementInScrollChild: Window does not exist!")
		return
	end
	
	local elementX,elementY = WindowGetScreenPosition(element)
	local parentX,parentY = WindowGetScreenPosition(scrollChild)
	local maxOffset = WindowGetDimensions(scrollChild)
	local scrollOffset = elementX - parentX
	
	-- sanity checks
	if( scrollOffset < 0 ) then
	    scrollOffset = 0
	end
	if( scrollOffset > maxOffset ) then
	    scrollOffset = maxOffset
	end
	
	HorizontalScrollWindowSetOffset(scrollWindow, scrollOffset)
end

-- Append label text with ellipsis (...) if label text width exceeds label width
-- Used by the function that sets window titles too, so that all titles don't extend beyond the window that contains them
function WindowUtils.FitTextToLabel(labelName, labelText, isTitle )
	
local DEBUG = false -- enable for verbose debugging of this function

	local labelWindowName = labelName
	if isTitle then
		labelText = wstring.upper(labelText)
		labelWindowName = labelName.."Chrome_UO_TitleBar_WindowTitle"	
if DEBUG then Debug.Print( L"Called WindowUtils.FitTextToLabel() to set the title for window ''"..StringToWString(labelName)..L"'' to ''"..labelText..L"''" ) end
	else
if DEBUG then Debug.Print( L"Called WindowUtils.FitTextToLabel( "..StringToWString(labelWindowName)..L", "..labelText..L" )" ) end
	end

	if labelWindowName == nil or labelText == nil or labelWindowName == "" or labelText == "" or labelText == L"" then
	   --Debug.Print("ERROR in WindowUtils.FitTextToLabel()! Window name or text is bad")
	   return 0
	end

    LabelSetWordWrap(labelWindowName, false)
	local labelX, labelY = WindowGetDimensions(labelName)
	if isTitle then
		labelX = labelX - 55 -- The window has about 55 pixels of spacing on both ends total that the title shouldn't use.
	end
	LabelSetText( labelWindowName, labelText )
	local textX, textY = LabelGetTextDimensions(labelWindowName)
	
if DEBUG then Debug.Print( L"The space allowed for this label is "..labelX..L" pixels." ) end
if DEBUG then Debug.Print( L"The current text size is "..textX..L" pixels." ) end

    local text = labelText

	if not textX or not labelX then
		return
	end
	
	while (textX  > labelX) and (text:len() > 1) do
		text = wstring.sub(text, 1, -2)
if DEBUG then Debug.Print( L"The text width ("..textX..L") is still greater than the label width ("..labelX..L"), so we're changing the text to ''"..text..L"...''" ) end		
		LabelSetText(labelWindowName, text..L"...")
		textX, textY = LabelGetTextDimensions(labelWindowName)
if DEBUG then Debug.Print( L"The new text size is width="..textX..L" height="..textY ) end
	end
if DEBUG then Debug.Print( L"The text width ("..textX..L") is less than the label width ("..labelX..L"), so we are done." ) end		
end

-- Local Functions
function WindowUtils.CopyAnchors( sourceWindow, destWindow, xOffset, yOffset )

    WindowClearAnchors( destWindow )

    local numAnchors = WindowGetAnchorCount( sourceWindow )
    for index = 1, numAnchors
    do
        local point, relativePoint, relativeTo, xoffs, yoffs = WindowGetAnchor( sourceWindow, index )           
        WindowAddAnchor( destWindow , point, relativeTo, relativePoint, xoffs+xOffset, yoffs+yOffset )
    end
end

function WindowUtils.CopyScreenPosition( sourceWindow, destWindow, xOffset, yOffset )
    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local screenX, screenY = WindowGetScreenPosition( sourceWindow )        
    
    WindowClearAnchors( destWindow )
    if type(destWindow) == "string" and string.find(destWindow, "^Hotbar%d+$") then
        local barScale = tonumber(WindowGetScale(destWindow)) or uiScale
        if barScale <= 0 then barScale = 1.0 end
        local offX = math.floor( (screenX + xOffset) / barScale + 0.5 )
        local offY = math.floor( (screenY + yOffset) / barScale + 0.5 )
        WindowSetOffsetFromParent(destWindow, offX, offY)
    else
        local xPos = math.floor( (screenX + xOffset)/uiScale + 0.5 )
        local yPos = math.floor( (screenY + yOffset)/uiScale + 0.5 )
        WindowAddAnchor(destWindow,"topleft","Root","topleft",xPos,yPos)
    end
end

function WindowUtils.CopySize( sourceWindow, destWindow, xOffset, yOffset, offsetInDestCoords )
        
    local width, height = WindowGetDimensions( sourceWindow )
           
    local sourceScale = WindowGetScale( sourceWindow )
    local destScale   = WindowGetScale( destWindow )
    local scaleConvert = destScale / sourceScale
    
    if( offsetInDestCoords ) 
    then
        width  = width*scaleConvert + xOffset
        height = height*scaleConvert + yOffset
    else
        width  = (width + xOffset) * scaleConvert
        height = (height + yOffset)* scaleConvert
    end
    
    WindowSetDimensions( destWindow, width, height ) 
end

function WindowUtils.GetScaledScreenPosition( sourceWindow )
    local uiScale = InterfaceCore.scale
    local screenX, screenY = WindowGetScreenPosition( sourceWindow )        
    
    local xPos = math.floor( screenX/uiScale + 0.5 )
    local yPos = math.floor( screenY/uiScale + 0.5 )
    
    --Debug.Print("GetScaledScreenPosition "..destWindow..": "..xPos..", "..yPos)
    
    return xPos, yPos
end

-- Debugging purposes. Used for creating visible outlines of windows passed into this function.
-- Make sure to use DestroyWindowOutline during window destruction as well.
function WindowUtils.CreateWindowOutline(windowName)
	local debugWindow = "DebugWindowOutline_"..windowName
	
	if(DoesWindowNameExist(debugWindow) == false) then
		CreateWindowFromTemplate(debugWindow, "SnapWindowTemplate", "Root")
		WindowUtils.CopySize( windowName, debugWindow, 0, 0 )
	    
		WindowClearAnchors(debugWindow)
		WindowAddAnchor(debugWindow, "topleft", windowName, "topleft", 0, 0)
	    
		WindowSetShowing(debugWindow, true)
	end
end

function WindowUtils.DestroyWindowOutline(windowName)
	local debugWindow = "DebugWindowOutline_"..windowName
	if(DoesWindowNameExist(debugWindow) == true) then
		DestroyWindow(debugWindow)
	end
end

----------------------------
-- Snapping functionality
----------------------------

local _prevSnappableWindows = (SnapUtils and SnapUtils.SnappableWindows) or {}
SnapUtils = {}
SnapUtils.SnappableWindows = _prevSnappableWindows

SnapUtils.CurWindow = nil
SnapUtils.SnapWindow = nil
SnapUtils.SnapIndex = nil

SnapUtils.ANCHOR_POINT_TOP_LEFT       = 1
SnapUtils.ANCHOR_POINT_TOP            = 2
SnapUtils.ANCHOR_POINT_TOP_RIGHT      = 3
SnapUtils.ANCHOR_POINT_LEFT           = 4
SnapUtils.ANCHOR_POINT_CENTER         = 5
SnapUtils.ANCHOR_POINT_RIGHT          = 6
SnapUtils.ANCHOR_POINT_BOTTOM_LEFT    = 7
SnapUtils.ANCHOR_POINT_BOTTOM         = 8
SnapUtils.ANCHOR_POINT_BOTTOM_RIGHT   = 9

SnapUtils.ANCHOR_POINTS =
{ 
    [SnapUtils.ANCHOR_POINT_TOP_LEFT      ] = { name="topleft",       widthMultipler=0.0,  heightMultiplier=0.0 },
    [SnapUtils.ANCHOR_POINT_TOP           ] = { name="top",           widthMultipler=0.5,  heightMultiplier=0.0 },
    [SnapUtils.ANCHOR_POINT_TOP_RIGHT     ] = { name="topright",      widthMultipler=1.0,  heightMultiplier=0.0 },
    [SnapUtils.ANCHOR_POINT_LEFT          ] = { name="left",          widthMultipler=0.0,  heightMultiplier=0.5 },
    [SnapUtils.ANCHOR_POINT_CENTER        ] = { name="center",        widthMultipler=0.5,  heightMultiplier=0.5 },
    [SnapUtils.ANCHOR_POINT_RIGHT         ] = { name="right",         widthMultipler=1.0,  heightMultiplier=0.5 },
    [SnapUtils.ANCHOR_POINT_BOTTOM_LEFT   ] = { name="bottomleft",    widthMultipler=0.0,  heightMultiplier=1.0 },
    [SnapUtils.ANCHOR_POINT_BOTTOM        ] = { name="bottom",        widthMultipler=0.5,  heightMultiplier=1.0 },
    [SnapUtils.ANCHOR_POINT_BOTTOM_RIGHT  ] = { name="bottomright",   widthMultipler=1.0,  heightMultiplier=1.0 },
}

SnapUtils.SNAP_PAIRS =
{ 
    -- Window 1                                 -- Window 2
    {SnapUtils.ANCHOR_POINT_TOP_LEFT,         SnapUtils.ANCHOR_POINT_BOTTOM_LEFT },
    {SnapUtils.ANCHOR_POINT_TOP_LEFT,         SnapUtils.ANCHOR_POINT_TOP_RIGHT },
    {SnapUtils.ANCHOR_POINT_TOP,              SnapUtils.ANCHOR_POINT_BOTTOM },
    {SnapUtils.ANCHOR_POINT_TOP_RIGHT,        SnapUtils.ANCHOR_POINT_BOTTOM_RIGHT },
    {SnapUtils.ANCHOR_POINT_TOP_RIGHT,        SnapUtils.ANCHOR_POINT_TOP_LEFT },
    {SnapUtils.ANCHOR_POINT_LEFT,             SnapUtils.ANCHOR_POINT_RIGHT },
    {SnapUtils.ANCHOR_POINT_RIGHT,            SnapUtils.ANCHOR_POINT_LEFT },
    {SnapUtils.ANCHOR_POINT_RIGHT,            SnapUtils.ANCHOR_POINT_LEFT },
    {SnapUtils.ANCHOR_POINT_BOTTOM_LEFT,      SnapUtils.ANCHOR_POINT_BOTTOM_RIGHT },
    {SnapUtils.ANCHOR_POINT_BOTTOM_LEFT,      SnapUtils.ANCHOR_POINT_TOP_LEFT },
    {SnapUtils.ANCHOR_POINT_BOTTOM,           SnapUtils.ANCHOR_POINT_TOP },    
    {SnapUtils.ANCHOR_POINT_BOTTOM_RIGHT,     SnapUtils.ANCHOR_POINT_TOP_RIGHT },
    {SnapUtils.ANCHOR_POINT_BOTTOM_RIGHT,     SnapUtils.ANCHOR_POINT_BOTTOM_LEFT },
}

function SnapUtils.GetAnchorDistance( anchorsList1, anchor1, anchorsList2, anchor2 )

    local xDistance = anchorsList1[anchor1].x - anchorsList2[anchor2].x 
    local yDistance = anchorsList1[anchor1].y - anchorsList2[anchor2].y 

    return math.sqrt( xDistance*xDistance + yDistance*yDistance )
end

-- BUG-573: Reusable scratch anchor coordinate buffers (0 table allocs per drag frame)
SnapUtils._AnchorBufA = SnapUtils._AnchorBufA or {}
SnapUtils._AnchorBufB = SnapUtils._AnchorBufB or {}
SnapUtils.MovingWindows = SnapUtils.MovingWindows or {}

function SnapUtils.ComputeAnchorScreenPositions( windowName, outBuf )

    local screenX, screenY = WindowGetScreenPosition( windowName ) 
    
    local width, height = WindowGetDimensions( windowName ) 
    local scale = WindowGetScale( windowName ) 
        
    width   = width*scale
    height  = height*scale
    
    -- Compute the XY coordinates for each anchor point (reuse outBuf when provided)
    local positions = outBuf or {}
    for index, anchorPoint in ipairs( SnapUtils.ANCHOR_POINTS )
    do
        local pt = positions[index]
        if pt then
            pt.x = screenX + width*anchorPoint.widthMultipler
            pt.y = screenY + height*anchorPoint.heightMultiplier
        else
            positions[index] = {
                x = screenX + width*anchorPoint.widthMultipler,
                y = screenY + height*anchorPoint.heightMultiplier
            }
        end
    end   
    
    return positions

end

function SnapUtils.EnsureSnapPreviewWindow( windowName )
    local scale = WindowGetScale(windowName) or 1.0
    if not DoesWindowNameExist("SnapWindow") then
        CreateWindowFromTemplate("SnapWindow", "ArtemisSnapPreviewTemplate", "Root")
        if not DoesWindowNameExist("SnapWindow") then
            CreateWindowFromTemplate("SnapWindow", "ArtemisCardTemplate", "Root")
        end
    end
    if DoesWindowNameExist("SnapWindow") then
        WindowSetMovable("SnapWindow", false)
        WindowSetHandleInput("SnapWindow", false)
        if DoesWindowNameExist("SnapWindowFill") then
            WindowSetTintColor("SnapWindowFill", 35, 190, 255)
            WindowSetAlpha("SnapWindowFill", 0.06)
        end
        if DoesWindowNameExist("SnapWindowBorder") then
            WindowSetAlpha("SnapWindowBorder", 0.0)
        end
        if DoesWindowNameExist("SnapWindowBG") then
            WindowSetTintColor("SnapWindowBG", 35, 190, 255)
            WindowSetAlpha("SnapWindowBG", 0.06)
        end
        if DoesWindowNameExist("SnapWindowAccent") then
            WindowSetAlpha("SnapWindowAccent", 0.0)
        end

        -- Guarantee 4 crisp 3px cyan outline edges even if XML was not reloaded
        local edgeDefs = {
            { name = "SnapWindowTop",    w = 10, h = 3, p1 = "topleft",     p2 = "topright" },
            { name = "SnapWindowBottom", w = 10, h = 3, p1 = "bottomleft",  p2 = "bottomright" },
            { name = "SnapWindowLeft",   w = 3,  h = 10, p1 = "topleft",    p2 = "bottomleft" },
            { name = "SnapWindowRight",  w = 3,  h = 10, p1 = "topright",   p2 = "bottomright" },
        }
        for _, ed in ipairs(edgeDefs) do
            if not DoesWindowNameExist(ed.name) then
                CreateWindowFromTemplate(ed.name, "ArtemisOverlayRectTemplate", "SnapWindow")
                if DoesWindowNameExist(ed.name) then
                    WindowSetDimensions(ed.name, ed.w, ed.h)
                    WindowClearAnchors(ed.name)
                    WindowAddAnchor(ed.name, ed.p1, "SnapWindow", ed.p1, 0, 0)
                    WindowAddAnchor(ed.name, ed.p2, "SnapWindow", ed.p2, 0, 0)
                end
            end
            if DoesWindowNameExist(ed.name) then
                WindowSetTintColor(ed.name, 56, 230, 255)
                WindowSetAlpha(ed.name, 0.95)
            end
        end

        WindowSetScale("SnapWindow", scale)
        WindowUtils.CopySize( windowName, "SnapWindow", 0, 0 )
        WindowSetShowing("SnapWindow", false)
    end
end

function SnapUtils.AttachToMovingWindow( windowName )
    if not windowName or not DoesWindowNameExist(windowName) then
        return
    end
    if Artemis and Artemis.ControlBar and Artemis.ControlBar.SyncSnappableWindows then
        Artemis.ControlBar.SyncSnappableWindows()
    end
    SnapUtils.SnappableWindows[windowName] = true
    SnapUtils.MovingWindows = SnapUtils.MovingWindows or {}
    SnapUtils.MovingWindows[windowName] = true
    SnapUtils.EnsureSnapPreviewWindow(windowName)
    SnapUtils.CurWindow = windowName
end

function SnapUtils.StartWindowSnap( windowName )
	if ( not Interface.EnableSnapping) then
		SnapUtils.MovingWindows = SnapUtils.MovingWindows or {}
		if windowName then SnapUtils.MovingWindows[windowName] = true end
		WindowSetMoving(windowName,true)
		return 
	end
    SnapUtils.AttachToMovingWindow(windowName)
	SnapUtils._InStartSnap = true
	WindowSetMoving(windowName,true)
	SnapUtils._InStartSnap = false
end

function SnapUtils.EndWindowSnap( windowName )
    local targetWin = SnapUtils.CurWindow or windowName
    if targetWin and SnapUtils.MovingWindows then
        SnapUtils.MovingWindows[targetWin] = nil
    end
    if windowName and SnapUtils.MovingWindows then
        SnapUtils.MovingWindows[windowName] = nil
    end
    local didSnap = false
    if( SnapUtils.SnapWindow and targetWin and DoesWindowNameExist(targetWin) and DoesWindowNameExist("SnapWindow") and WindowGetShowing("SnapWindow") ) then
        local snapX, snapY = SnapUtils.LastSnapX, SnapUtils.LastSnapY
        if snapX == nil or snapY == nil then
            snapX, snapY = WindowGetScreenPosition("SnapWindow")
        end
        WindowUtils.CopyScreenPosition( "SnapWindow", targetWin, 0, 0)
        didSnap = true
        if Hotbar and Hotbar.GroupMoveState and Hotbar.GroupMoveState.leader == targetWin and snapX ~= nil and snapY ~= nil then
            Hotbar.GroupMoveState.snappedLX = tonumber(snapX)
            Hotbar.GroupMoveState.snappedLY = tonumber(snapY)
        end
    end
    SnapUtils.SnapWindow = nil
    SnapUtils.LastSnapX = nil
    SnapUtils.LastSnapY = nil
    if DoesWindowNameExist("SnapWindow") then
        WindowSetShowing("SnapWindow", false)
    end
    if targetWin and DoesWindowNameExist(targetWin) then
        local isGroupMoveLeader = (Hotbar and Hotbar.GroupMoveState and Hotbar.GroupMoveState.leader == targetWin)
        if not isGroupMoveLeader and Artemis and Artemis.ClampToScreen and Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen then
            pcall(Artemis.ControlBar.ClampWindowToScreen, targetWin)
            didSnap = true
        end
        if didSnap and not isGroupMoveLeader then
            local isPartyManaged = (targetWin == "ArtemisPartyDockWindow" or targetWin == "ArtemisTacticalFocusHUD")
            if isPartyManaged then
                if WindowUtils and WindowUtils.openWindows then
                    WindowUtils.openWindows[targetWin] = nil
                end
                if targetWin == "ArtemisPartyDockWindow" and PartyWindow and PartyWindow.SaveDockPosition then
                    pcall(PartyWindow.SaveDockPosition, true)
                elseif targetWin == "ArtemisTacticalFocusHUD" and TacticalFocusHUD and TacticalFocusHUD.SavePosition then
                    pcall(TacticalFocusHUD.SavePosition, true)
                end
            elseif type(targetWin) == "string" and string.find(targetWin, "^Hotbar%d+$") and Hotbar and Hotbar.SaveHotbarPosition then
                pcall(Hotbar.SaveHotbarPosition, targetWin, false)
            else
                if Artemis and Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[targetWin] and Artemis.UI.SaveWindowPos then
                    pcall(Artemis.UI.SaveWindowPos, targetWin)
                end
                if WindowUtils and WindowUtils.openWindows and WindowUtils.SaveWindowPosition then
                    WindowUtils.openWindows[targetWin] = true
                    pcall(WindowUtils.SaveWindowPosition, targetWin, false, targetWin)
                end
            end
            if (targetWin == "ChatWindow" or targetWin == "ChatWindow2") and ChatWindow and ChatWindow.SaveSettings then
                if ChatWindow.OnGlobalLButtonUp then
                    pcall(ChatWindow.OnGlobalLButtonUp)
                end
                pcall(ChatWindow.SaveSettings)
            end
        elseif targetWin == "ArtemisPartyDockWindow" or targetWin == "ArtemisTacticalFocusHUD" then
            if WindowUtils and WindowUtils.openWindows then
                WindowUtils.openWindows[targetWin] = nil
            end
        end
    end
end

function SnapUtils.SnapUpdate( timePassed )
    -- BUG-573: Event-driven idle fast-exit (0.00ms / 0 C++ calls when no window is actively moving)
    local movingTbl = SnapUtils.MovingWindows
    local hasMoving = (SnapUtils.CurWindow ~= nil) or (movingTbl ~= nil and next(movingTbl) ~= nil)
    local hasGroupMove = (Hotbar and Hotbar.GroupMoveState ~= nil)

    if not hasMoving and not hasGroupMove then
        -- When Global UI Lock is ON, keep a lightweight 4Hz guard for native C++ movable="true" windows
        if Artemis and Artemis.UILock then
            SnapUtils._LockPollAccum = (SnapUtils._LockPollAccum or 0) + (tonumber(timePassed) or 0.016)
            if SnapUtils._LockPollAccum < 0.25 then
                return
            end
            SnapUtils._LockPollAccum = 0
            for wName, _ in pairs(SnapUtils.SnappableWindows) do
                if not DoesWindowNameExist(wName) then
                    SnapUtils.SnappableWindows[wName] = nil
                elseif wName ~= "ArtemisViewportPanel" and wName ~= "ArtemisConsoleWindow" and WindowGetMoving(wName) then
                    if Artemis._RawWindowSetMoving then
                        Artemis._RawWindowSetMoving(wName, false)
                    else
                        WindowSetMoving(wName, false)
                    end
                    if Artemis.ControlBar and Artemis.ControlBar.RestoreAllWindowPositions then
                        Artemis.ControlBar.RestoreAllWindowPositions()
                    end
                    return
                end
            end
        end
        return
    end

    -- Block C++ native movable="true" windows when Global UI Lock is ON
    if Artemis and Artemis.UILock then
        if Hotbar and Hotbar.GroupMoveState and Hotbar.EndGroupMove then
            Hotbar.EndGroupMove(true)
        end
        if movingTbl then
            for wName, _ in pairs(movingTbl) do
                if not DoesWindowNameExist(wName) or not WindowGetMoving(wName) then
                    movingTbl[wName] = nil
                elseif wName ~= "ArtemisViewportPanel" and wName ~= "ArtemisConsoleWindow" then
                    movingTbl[wName] = nil
                    if Artemis._RawWindowSetMoving then
                        Artemis._RawWindowSetMoving(wName, false)
                    else
                        WindowSetMoving(wName, false)
                    end
                    if Artemis.ControlBar and Artemis.ControlBar.RestoreAllWindowPositions then
                        Artemis.ControlBar.RestoreAllWindowPositions()
                    end
                    return
                end
            end
        end
    end

    -- Track active moving windows from MovingWindows set (event-driven via WindowSetMoving wrapper)
    if movingTbl then
        for wName, _ in pairs(movingTbl) do
            if not DoesWindowNameExist(wName) or not WindowGetMoving(wName) then
                movingTbl[wName] = nil
                if SnapUtils.CurWindow == wName then
                    SnapUtils.EndWindowSnap(wName)
                    SnapUtils.CurWindow = nil
                elseif Artemis and Artemis.ClampToScreen and Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen and DoesWindowNameExist(wName) then
                    if not (Hotbar and Hotbar.GroupMoveState and Hotbar.GroupMoveState.leader == wName) then
                        pcall(Artemis.ControlBar.ClampWindowToScreen, wName)
                    end
                end
            elseif Interface and Interface.EnableSnapping and wName ~= "SnapWindow" and wName ~= SnapUtils.CurWindow then
                SnapUtils.AttachToMovingWindow(wName)
            end
        end
    end

    if( SnapUtils.CurWindow ) then
		if( WindowGetMoving(SnapUtils.CurWindow) == false or DoesWindowNameExist(SnapUtils.CurWindow) == false ) then
		    SnapUtils.EndWindowSnap( SnapUtils.CurWindow )
			SnapUtils.CurWindow = nil
		else
		    SnapUtils.FindSnap()
	    end
    elseif DoesWindowNameExist("SnapWindow") and WindowGetShowing("SnapWindow") then
        WindowSetShowing("SnapWindow", false)
    end

    -- BUG-237: Rigid per-frame member follow & automatic drop finalization for Hotbar Shift+Drag group move
    if Hotbar and Hotbar.GroupMoveState then
        local gm = Hotbar.GroupMoveState
        local leader = gm.leader
        if leader and DoesWindowNameExist(leader) and WindowGetMoving(leader) then
            if Hotbar.SyncGroupMoveMembers then
                Hotbar.SyncGroupMoveMembers()
            end
        elseif Hotbar.EndGroupMove then
            Hotbar.EndGroupMove(true)
        end
    end
end

function SnapUtils.FindSnap()
    local curWin = SnapUtils.CurWindow
    if not curWin or not DoesWindowNameExist(curWin) then
        return false
    end

    local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
    local sw = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x) or 1920
    local sh = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y) or 1080

    local curX, curY = WindowGetScreenPosition(curWin)
    local curW, curH = WindowGetDimensions(curWin)
    local curScale   = WindowGetScale(curWin) or uiScale
    local w1 = (tonumber(curW) or 0) * curScale
    local h1 = (tonumber(curH) or 0) * curScale
    if w1 <= 4 or h1 <= 4 then
        return false
    end

    local left1   = curX
    local top1    = curY
    local right1  = curX + w1
    local bottom1 = curY + h1
    local cx1     = curX + w1 * 0.5
    local cy1     = curY + h1 * 0.5

    local function isAllowedPos(nx, ny)
        if Artemis and Artemis.ClampToScreen then
            if nx < -2 or ny < -2 or (nx + w1) > (sw + 2) or (ny + h1) > (sh + 2) then
                return false
            end
        end
        return true
    end

    local maxPointDist   = 28
    local maxEdgeDist    = 24
    local alignThreshold = 22
    local screenEdgeDist = 16

    local bestScore = 99999
    local bestX     = nil
    local bestY     = nil
    local bestWin   = nil

    local anchorPositions = SnapUtils.ComputeAnchorScreenPositions(curWin, SnapUtils._AnchorBufA)

    for windowName, _ in pairs(SnapUtils.SnappableWindows) do
        if not DoesWindowNameExist(windowName) then
            SnapUtils.SnappableWindows[windowName] = nil
        elseif windowName ~= curWin and windowName ~= "SnapWindow"
            and not (SnapUtils.GroupIgnoredWindows and SnapUtils.GroupIgnoredWindows[windowName])
            and WindowGetShowing(windowName) then
            -- 1. Corner & Center Point Snap (SNAP_PAIRS)
            local comparePositions = SnapUtils.ComputeAnchorScreenPositions(windowName, SnapUtils._AnchorBufB)
            for _, snapPair in ipairs(SnapUtils.SNAP_PAIRS) do
                local dist = SnapUtils.GetAnchorDistance(anchorPositions, snapPair[1], comparePositions, snapPair[2])
                if dist <= maxPointDist and dist < bestScore then
                    local dx = comparePositions[snapPair[2]].x - anchorPositions[snapPair[1]].x
                    local dy = comparePositions[snapPair[2]].y - anchorPositions[snapPair[1]].y
                    local nx = left1 + dx
                    local ny = top1 + dy
                    if isAllowedPos(nx, ny) then
                        bestScore = dist
                        bestX     = nx
                        bestY     = ny
                        bestWin   = windowName
                    end
                end
            end

            -- 2. Continuous Edge Sliding Snap (works anywhere along the touching edge, even for different window sizes!)
            local left2, top2 = WindowGetScreenPosition(windowName)
            local rw2, rh2    = WindowGetDimensions(windowName)
            local sc2         = WindowGetScale(windowName) or uiScale
            local w2          = (tonumber(rw2) or 0) * sc2
            local h2          = (tonumber(rh2) or 0) * sc2

            if w2 > 4 and h2 > 4 then
                local right2  = left2 + w2
                local bottom2 = top2 + h2
                local cx2     = left2 + w2 * 0.5
                local cy2     = top2 + h2 * 0.5

                -- Vertical overlap -> check Left/Right edge touch
                local vOverlap = math.min(bottom1, bottom2) - math.max(top1, top2)
                if vOverlap >= -16 then
                    local hCandidates = {
                        { dist = math.abs(left1 - right2), nx = right2 },
                        { dist = math.abs(right1 - left2), nx = left2 - w1 },
                    }
                    for _, hc in ipairs(hCandidates) do
                        local score = hc.dist + 2 -- slight priority to exact corner snap when tied
                        if hc.dist <= maxEdgeDist and score < bestScore then
                            local ny = top1
                            if math.abs(top1 - top2) <= alignThreshold then
                                ny = top2
                            elseif math.abs(bottom1 - bottom2) <= alignThreshold then
                                ny = bottom2 - h1
                            elseif math.abs(cy1 - cy2) <= alignThreshold then
                                ny = cy2 - h1 * 0.5
                            end
                            if isAllowedPos(hc.nx, ny) then
                                bestScore = score
                                bestX     = hc.nx
                                bestY     = ny
                                bestWin   = windowName
                            end
                        end
                    end
                end

                -- Horizontal overlap -> check Top/Bottom edge touch
                local hOverlap = math.min(right1, right2) - math.max(left1, left2)
                if hOverlap >= -16 then
                    local vCandidates = {
                        { dist = math.abs(top1 - bottom2), ny = bottom2 },
                        { dist = math.abs(bottom1 - top2), ny = top2 - h1 },
                    }
                    for _, vc in ipairs(vCandidates) do
                        local score = vc.dist + 2
                        if vc.dist <= maxEdgeDist and score < bestScore then
                            local nx = left1
                            if math.abs(left1 - left2) <= alignThreshold then
                                nx = left2
                            elseif math.abs(right1 - right2) <= alignThreshold then
                                nx = right2 - w1
                            elseif math.abs(cx1 - cx2) <= alignThreshold then
                                nx = cx2 - w1 * 0.5
                            end
                            if isAllowedPos(nx, vc.ny) then
                                bestScore = score
                                bestX     = nx
                                bestY     = vc.ny
                                bestWin   = windowName
                            end
                        end
                    end
                end
            end
        end
    end

    -- 3. Screen Border Snap (4 edges of the client window)
    if not bestWin then
        local sx = left1
        local sy = top1
        local snappedScreen = false
        if math.abs(left1) <= screenEdgeDist then
            sx = 0
            snappedScreen = true
        elseif math.abs(right1 - sw) <= screenEdgeDist then
            sx = sw - w1
            snappedScreen = true
        end
        if math.abs(top1) <= screenEdgeDist then
            sy = 0
            snappedScreen = true
        elseif math.abs(bottom1 - sh) <= screenEdgeDist then
            sy = sh - h1
            snappedScreen = true
        end
        if snappedScreen and isAllowedPos(sx, sy) then
            bestX   = sx
            bestY   = sy
            bestWin = "Root"
        end
    end

    SnapUtils.SnapWindow = bestWin
    SnapUtils.LastSnapX = bestWin and bestX or nil
    SnapUtils.LastSnapY = bestWin and bestY or nil
    if bestWin and bestX and bestY and DoesWindowNameExist("SnapWindow") then
        local uiX = math.floor((bestX / uiScale) + 0.5)
        local uiY = math.floor((bestY / uiScale) + 0.5)
        WindowClearAnchors("SnapWindow")
        WindowAddAnchor("SnapWindow", "topleft", "Root", "topleft", uiX, uiY)
        WindowSetShowing("SnapWindow", true)
        return true
    else
        if DoesWindowNameExist("SnapWindow") then
            WindowSetShowing("SnapWindow", false)
        end
    end

    return false
end

function WindowUtils.TrapClick()
end

WindowUtils.LastMessage = L""

function WindowUtils.SendOverheadText(message, hue, chat, ignoreLast)
		if (ignoreLast == nil) then
			ignoreLast = true
		end
		SystemData.Text = message
		SystemData.TextChannelID = 2
		SystemData.TextSourceID = WindowData.PlayerStatus.PlayerId
		SystemData.TextColor = hue
		OverheadText.ShowOverheadText()
		if (ignoreLast) then
			WindowUtils.LastMessage = message
		end
		if ( chat == true )	then
			PrintWStringToChatWindow(message, SystemData.ChatLogFilters.SYSTEM )
		end
end

function IsPartyMember( mobileId )
	local mid = tonumber(mobileId) or 0
	if mid <= 0 or not WindowData or not WindowData.PartyMember then
		return false
	end
	local count = tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS) or 0
	for i = 1, count do
		local entry = WindowData.PartyMember[i]
		if entry and tonumber(entry.memberId) == mid then
			return true
		end
	end
	return false
end
	




function WindowUtils.Aplpha(x, y, delta)
	
	local windowname = WindowUtils.GetActiveDialog()

	local originalWindow = windowname
	local text = string.find(windowname , "PaperdollWindow")
	if ( text ~= nil ) then
		windowname = "PperdollWindow"
		
	end
	
	
	
	text = string.find(windowname , "ContainerWindow")
	if ( text ~= nil ) then
		windowname = "ContainerWindowALPHA"
		if (SystemData.Settings.Interface.LegacyContainers) then
			return
		end
	end
	
	text = string.find(windowname , "PartyHealthBar_")
	if ( text ~= nil ) then
		windowname = "PrtyHealthBarALPHA"
	end
	
	text = string.find(windowname , "MobileHealthBar_")
	if ( text ~= nil ) or (windowname == "PetWindow") or (windowname == "MobilesOnScreenWindow") then
		
		windowname = "MobileHealthBarALPHA"

	end
	
	if(string.find(originalWindow,"ItemHealthBar")) then
		originalWindow = "DurabilityBar"
		windowname = "DurabilityBar"
	end
		
	local scale = WindowGetAlpha(originalWindow)
	
	
	text = string.find(windowname , "CourseMapWindow")
	if ( text ~= nil ) then
		windowname = "CourseMapWindowALPHA"
	end
	
	
	
	local endscale = delta * 0.05 + scale
	
	if (endscale < 1 and endscale > 0.01) then
		
		if (windowname == "PrtyHealthBarALPHA") then
			for i=1, HealthBarManager.MAX_PARTY_MEMBERS do
				if (PartyHealthBar.HasWindowByIndex(i)) then
					WindowSetAlpha("PartyHealthBar_" .. i, endscale)
					WindowSetFontAlpha("PartyHealthBar_" .. i, endscale)
				end
			end
		elseif (windowname == "MobileHealthBarALPHA") then
			for key, value in pairs(MobileHealthBar.hasWindow) do
				local windowName = "MobileHealthBar_"..key
				WindowSetAlpha(windowName, endscale)
				WindowSetFontAlpha(windowName, endscale)
			end
			WindowSetAlpha("PetWindow", endscale)
			WindowSetFontAlpha("PetWindow", endscale)
			WindowSetAlpha("MobilesOnScreenWindow", endscale)
			WindowSetFontAlpha("MobilesOnScreenWindow", endscale)
			WindowSetAlpha("YellowDockspot", endscale)
			WindowSetFontAlpha("YellowDockspot", endscale)
			WindowSetAlpha("GreyDockspot", endscale)
			WindowSetFontAlpha("GreyDockspot", endscale)
			WindowSetAlpha("BlueDockspot", endscale)
			WindowSetFontAlpha("BlueDockspot", endscale)
			WindowSetAlpha("RedDockspot", endscale)
			WindowSetFontAlpha("RedDockspot", endscale)
			WindowSetAlpha("GreenDockspot", endscale)
			WindowSetFontAlpha("GreenDockspot", endscale)
			WindowSetAlpha("OrangeDockspot", endscale)
			WindowSetFontAlpha("OrangeDockspot", endscale)
		elseif (windowname == "MapWindow") then
			if (MapWindow and MapWindow.Big) then
				windowname = "MapWindowBig"
			else
				windowname = "MapWindow"
			end
			WindowSetAlpha(originalWindow, endscale)
			WindowSetFontAlpha(originalWindow, endscale)
		elseif(windowname == "PperdollWindow") then
			WindowSetAlpha(originalWindow, endscale)
			WindowSetFontAlpha(originalWindow, endscale)
		elseif(windowname == "CourseMapWindowALPHA") then
			WindowSetAlpha(originalWindow, endscale)

		elseif (string.find(originalWindow, "hotbar")) then
			for slot = 1, Hotbar.NUM_BUTTONS do
			   local element = originalWindow.."Button"..slot

			   WindowSetAlpha(element .. "Cooldown", endscale)
			end	
			WindowSetAlpha(originalWindow, endscale)
			WindowSetFontAlpha(originalWindow, endscale)
		elseif (originalWindow == "StatusWindow") then
			WindowSetAlpha(originalWindow, endscale)
			WindowSetFontAlpha(originalWindow, endscale)
			WindowSetAlpha("WarButton", endscale)
		else
			WindowSetAlpha(originalWindow, endscale)
			WindowSetFontAlpha(originalWindow, endscale)
		end
		
		Interface.SaveNumber( windowname.."ALP", endscale )
	end
	
end

function WindowUtils.Scale(x, y, delta)
	local maxScale = 1.5
	if (WindowUtils.ToggleAlpha) then
		WindowUtils.Aplpha(x, y, delta)
	elseif (WindowUtils.ToggleScale) then
		local windowname = WindowUtils.GetActiveDialog()

		local originalWindow = windowname
		local text = string.find(windowname , "PaperdollWindow")
		if ( text ~= nil ) then
			windowname = "PperdollWindow"
			
		end
		
		
		
		text = string.find(windowname , "ContainerWindow")
		if ( text ~= nil ) then
			windowname = "ContainerWindowSCALE"
			if (SystemData.Settings.Interface.LegacyContainers) then
				return
			end
		end
		
		text = string.find(windowname , "PartyHealthBar_")
		if ( text ~= nil ) then
			windowname = "PrtyHealthBarSCALE"
		end
		
		text = string.find(windowname , "MobileHealthBar_")
		if ( text ~= nil ) or (windowname == "PetWindow") or (windowname == "MobilesOnScreenWindow") then
			
			local mobileId = WindowGetId(windowname)
			windowname = "MobileHealthBarSCALE"
		end
		
		if(string.find(originalWindow,"ItemHealthBar")) then
			originalWindow = "DurabilityBar"
			windowname = "DurabilityBar"
		end
		local scale = WindowGetScale(originalWindow)
		
		text = string.find(windowname , "GenericGump")
		if ( text ~= nil ) then
			windowname = "GGump"
			maxScale = 3.0
		end
		
		text = string.find(windowname , "CourseMapWindow")
		if ( text ~= nil ) then
			windowname = "CourseMapWindowSCALE"
			maxScale = 3.0
		end

		
		local endscale = delta * 0.05 + scale
		
		if (endscale < maxScale and endscale > 0.25) then
			if (windowname == "GGump") then
				GenericGump.GGumps[originalWindow] = endscale
			end
			
			if (windowname == "PrtyHealthBarSCALE") then
				for i=1, HealthBarManager.MAX_PARTY_MEMBERS do
					if (PartyHealthBar.HasWindowByIndex(i)) then
						WindowSetScale("PartyHealthBar_" .. i, endscale)
					end
				end
			elseif (windowname == "TargetWindow") then
				WindowSetScale(originalWindow, endscale)
				for i = 1, #TargetWindow.Buttons do
					if DoesWindowNameExist(TargetWindow.Buttons[i]) then
						WindowSetScale(TargetWindow.Buttons[i],endscale - (endscale / 4))
					end
				end
			elseif (windowname == "MobileHealthBarSCALE") then
				for key, value in pairs(MobileHealthBar.hasWindow) do
					local windowName = "MobileHealthBar_"..key
					WindowSetScale(windowName, endscale)
				end
				WindowSetScale("PetWindow", endscale)
				WindowSetScale("MobilesOnScreenWindow", endscale)
				WindowSetScale("YellowDockspot", endscale)
				WindowSetScale("GreyDockspot", endscale)
				WindowSetScale("BlueDockspot", endscale)
				WindowSetScale("RedDockspot", endscale)
				WindowSetScale("GreenDockspot", endscale)
				WindowSetScale("OrangeDockspot", endscale)
				MobilesOnScreen.BarScale = endscale				
				MobilesOnScreen.isDirty= true
			elseif (windowname == "MapWindow") then
				if (MapWindow and MapWindow.Big) then
					windowname = "MapWindowBig"
				else
					windowname = "MapWindow"
				end
				WindowSetScale(originalWindow, endscale)
				-- BUG-128: Preserve Artemis MapWindow 4-step text scale instead of overwriting with legacy 0.9
				if MapWindow and MapWindow.ApplyTextScale then
					pcall(MapWindow.ApplyTextScale)
				else
					if DoesWindowNameExist("MapWindowCoordsText") then WindowSetScale("MapWindowCoordsText", 0.9 * InterfaceCore.scale) end
					if DoesWindowNameExist("MapWindowPlayerCoordsText") then WindowSetScale("MapWindowPlayerCoordsText", 0.9 * InterfaceCore.scale) end
				end
				if DoesWindowNameExist("MapWindowCenterOnPlayerButton") then WindowSetScale("MapWindowCenterOnPlayerButton", 0.9 * InterfaceCore.scale) end
				if DoesWindowNameExist("MapWindowCenterOnPlayerLabel") then WindowSetScale("MapWindowCenterOnPlayerLabel", 0.9 * InterfaceCore.scale) end
				if DoesWindowNameExist("MapWindowTiltButton") then WindowSetScale("MapWindowTiltButton", 0.9 * InterfaceCore.scale) end
				if DoesWindowNameExist("MapWindowTiltLabel") then WindowSetScale("MapWindowTiltLabel", 0.9 * InterfaceCore.scale) end
			elseif(windowname == "PperdollWindow") then
				WindowSetScale(originalWindow, endscale)
				local paperdollId = WindowGetId(originalWindow)
				PaperdollWindow.UpdatePaperdoll(originalWindow,paperdollId, true)
			elseif(windowname == "CourseMapWindowSCALE") then
				WindowSetScale(originalWindow, endscale)
				local width, height = WindowGetDimensions(originalWindow.."Texture")
				CourseMapWindow.CurrMapSize.width = width * endscale
				CourseMapWindow.CurrMapSize.height = height * endscale
				
				CourseMapWindow.UpdatePoints()
			elseif (string.find(originalWindow, "hotbar")) then
				for slot = 1, Hotbar.NUM_BUTTONS do
				   local element = originalWindow.."Button"..slot

				   WindowSetScale(element .. "Cooldown", endscale)
				end	
				WindowSetScale(originalWindow, endscale)
			else
				
				WindowSetScale(originalWindow, endscale)
			end
			
			Interface.SaveNumber( windowname.."SC", endscale )
			if windowname == "ContainerWindowSCALE" then
				--Resize End
				ContainerWindow.LegacyGridDock(originalWindow)
				ContainerWindow.UpdateContents(WindowGetId(originalWindow))				
			end
		end
	end
end

function WindowUtils.LoadAlpha( windowname )
	if (windowname ~= nil) then
		
		local originalWindow = windowname
		local text = string.find(windowname , "PaperdollWindow")
		if ( text ~= nil ) then
			windowname = "PperdollWindow"
		end

		text = string.find(windowname , "ContainerWindow")
		if ( text ~= nil ) then
			windowname = "ContainerWindowALPHA"
			if (SystemData.Settings.Interface.LegacyContainers) then
				return
			end
		end
		text = string.find(windowname , "PartyHealthBar_")
		if ( text ~= nil ) then
			windowname = "PrtyHealthBarALPHA"
		end
		
		text = string.find(windowname , "MobileHealthBar_") or string.find(windowname , "MobileHealthBarSCALE")
		if ( text ~= nil ) then
			windowname = "MobileHealthBarALPHA"
		end

		text = string.find(windowname , "CourseMapWindow")
		if ( text ~= nil ) then
			windowname = "CourseMapWindowALPHA"
		end
		
		
		if (MapWindow and MapWindow.Big and windowname == "MapWindow") then
			windowname = "MapWindowBig"
		end
		local scale = Interface.LoadNumber( windowname.."ALP", -5 )
		

		if (scale ~= nil and scale ~= -5) then
			if (scale <  0.01) then
				scale = 0.01
			end

			
			if (windowname == "PrtyHealthBarALPHA") then
				for i=1, HealthBarManager.MAX_PARTY_MEMBERS do
					if (PartyHealthBar.HasWindowByIndex(i)) then
						WindowSetAlpha("PartyHealthBar_" .. i, scale)
						WindowSetFontAlpha("PartyHealthBar_" .. i, scale)
					end
				end
			elseif (windowname == "MobileHealthBarALPHA") then

				for key, value in pairs(MobileHealthBar.hasWindow) do
					if (not MobileHealthBar.ObjecHasWindow[key]) then
						local windowName = "MobileHealthBar_"..key
						if (not DoesWindowNameExist(windowName)) then
							continue
						end
						WindowSetAlpha(windowName, scale)
						WindowSetFontAlpha(windowName, scale)
						
					end
				end
				WindowSetAlpha("PetWindow", scale)
				WindowSetFontAlpha("PetWindow", scale)
				WindowSetAlpha("MobilesOnScreenWindow", scale)
				WindowSetFontAlpha("MobilesOnScreenWindow", scale)
				WindowSetAlpha("YellowDockspot", scale)
				WindowSetFontAlpha("YellowDockspot", scale)
				WindowSetAlpha("GreyDockspot", scale)
				WindowSetFontAlpha("GreyDockspot", scale)
				WindowSetAlpha("BlueDockspot", scale)
				WindowSetFontAlpha("BlueDockspot", scale)
				WindowSetAlpha("RedDockspot", scale)
				WindowSetFontAlpha("RedDockspot", scale)
				WindowSetAlpha("GreenDockspot", scale)
				WindowSetFontAlpha("GreenDockspot", scale)
				WindowSetAlpha("OrangeDockspot", scale)
				WindowSetFontAlpha("OrangeDockspot", scale)
			elseif (windowname == "MapWindow") then
				
				WindowSetAlpha(originalWindow, scale)
				WindowSetFontAlpha(originalWindow, scale)
			elseif(windowname == "PperdollWindow") then
				WindowSetAlpha(originalWindow, scale)
				WindowSetFontAlpha(originalWindow, scale)
			elseif(windowname == "CourseMapWindowALPHA") then
				WindowSetAlpha(originalWindow, scale)
			elseif (originalWindow == "StatusWindow") then
				WindowSetAlpha(originalWindow, scale)
				WindowSetFontAlpha(originalWindow, scale)
				WindowSetAlpha("WarButton", scale)
			else
				WindowSetAlpha(originalWindow, scale)
				WindowSetFontAlpha(originalWindow, scale)
			end
			
			
		end
	end
end

function WindowUtils.LoadScale( windowname, default )
	
	if (windowname ~= nil) then
		WindowUtils.LoadAlpha( windowname )
		
		local originalWindow = windowname
		local text = string.find(windowname , "PaperdollWindow")
		if ( text ~= nil ) then
			windowname = "PperdollWindow"
		end
		text = string.find(windowname , "GenericGump")
		if ( text ~= nil ) then
			
			windowname = "GGump"			
		end
		text = string.find(windowname , "ContainerWindow")
		if ( text ~= nil ) then
			windowname = "ContainerWindowSCALE"
			if (SystemData.Settings.Interface.LegacyContainers) then
				return
			end
		end
		text = string.find(windowname , "PartyHealthBar_")
		if ( text ~= nil ) then
			windowname = "PrtyHealthBarSCALE"
		end
		
		text = string.find(windowname , "MobileHealthBar_")
		if ( text ~= nil ) then
			windowname = "MobileHealthBarSCALE"
		end
		
		text = string.find(windowname , "CourseMapWindow")
		if ( text ~= nil ) then
			windowname = "CourseMapWindowSCALE"
		end
		
		
		if (MapWindow and MapWindow.Big and windowname == "MapWindow") then
			windowname = "MapWindowBig"
		end
		local scale = Interface.LoadNumber( windowname.."SC", -5 )
		

		if (scale ~= nil and scale ~= -5) then
			if (scale <  0.25) then
				scale = 0.25
			end
			if ((windowname == "CourseMapWindowSCALE"  or windowname == "GGump") and scale > 3) then
				scale = 3
			elseif (scale > 1.5) and not (windowname == "CourseMapWindowSCALE"  or windowname == "GGump") then
				scale = 1.5
			end
			
			if (windowname == "PrtyHealthBarSCALE") then
				for i=1, HealthBarManager.MAX_PARTY_MEMBERS do
					if (PartyHealthBar.HasWindowByIndex(i)) then
						WindowSetScale("PartyHealthBar_" .. i, scale)
					end
				end
			elseif (windowname == "TargetWindow") then
				WindowSetScale(originalWindow, scale)
				for i = 1, #TargetWindow.Buttons do
					if DoesWindowNameExist(TargetWindow.Buttons[i]) then
						WindowSetScale(TargetWindow.Buttons[i], scale - (scale / 4))
					end
				end
			elseif (windowname == "MobileHealthBarSCALE") then
				for key, value in pairs(MobileHealthBar.hasWindow) do

					local windowName = "MobileHealthBar_"..key
					if (not DoesWindowNameExist(windowName)) then
						continue
					end
					WindowSetDimensions(windowName, 190, 50)
					WindowSetScale(windowName, scale)
						
				end
				WindowSetScale("PetWindow", scale)
				WindowSetScale("MobilesOnScreenWindow", scale)
				
				WindowSetScale("YellowDockspot", scale)
				WindowSetScale("GreyDockspot", scale)
				WindowSetScale("BlueDockspot", scale)
				WindowSetScale("RedDockspot", scale)
				WindowSetScale("GreenDockspot", scale)
				WindowSetScale("OrangeDockspot", scale)
			elseif (windowname == "MapWindow") then
				
				WindowSetScale(originalWindow, scale)
				-- BUG-128: Preserve Artemis MapWindow 4-step text scale instead of overwriting with legacy 0.9
				if MapWindow and MapWindow.ApplyTextScale then
					pcall(MapWindow.ApplyTextScale)
				else
					if DoesWindowNameExist("MapWindowCoordsText") then WindowSetScale("MapWindowCoordsText", 0.9 * InterfaceCore.scale) end
					if DoesWindowNameExist("MapWindowPlayerCoordsText") then WindowSetScale("MapWindowPlayerCoordsText", 0.9 * InterfaceCore.scale) end
				end
				if DoesWindowNameExist("MapWindowCenterOnPlayerButton") then WindowSetScale("MapWindowCenterOnPlayerButton", 0.9 * InterfaceCore.scale) end
				if DoesWindowNameExist("MapWindowCenterOnPlayerLabel") then WindowSetScale("MapWindowCenterOnPlayerLabel", 0.9 * InterfaceCore.scale) end
				if DoesWindowNameExist("MapWindowTiltButton") then WindowSetScale("MapWindowTiltButton", 0.9 * InterfaceCore.scale) end
				if DoesWindowNameExist("MapWindowTiltLabel") then WindowSetScale("MapWindowTiltLabel", 0.9 * InterfaceCore.scale) end
				WindowUtils.RestoreWindowPosition(originalWindow)
			elseif(windowname == "PperdollWindow") then
				WindowSetScale(originalWindow, scale)
			elseif(windowname == "CourseMapWindowSCALE") then
				WindowSetScale(originalWindow, scale)
				local width, height = WindowGetDimensions(originalWindow.."Texture")
				CourseMapWindow.CurrMapSize.width = width * scale
				CourseMapWindow.CurrMapSize.height = height * scale
			else
				WindowSetScale(originalWindow, scale)
			end
			
			if (originalWindow == "StatusWindow") then

				if ( DoesWindowNameExist("GlowingEffectHealth")) then
					WindowClearAnchors("GlowingEffectHealth")
					WindowAddAnchor("GlowingEffectHealth", "center", "StatusWindowPortraitBg", "center", 14, 10)
					WindowSetScale("GlowingEffectHealth", scale)
				end
			end
			
		end
	end
end





function WindowUtils.SendOverheadText(message, hue, chat, ignoreLast)
	if (ignoreLast == nil) then
		ignoreLast = true
	end
	SystemData.Text = message
	SystemData.TextChannelID = 2
	SystemData.TextSourceID = WindowData.PlayerStatus.PlayerId
	SystemData.TextColor = hue
	OverheadText.ShowOverheadText()
	if ( chat == true )	then
		PrintWStringToChatWindow(message, SystemData.ChatLogFilters.SYSTEM )
	end
end

function IsPlayerDead()
	local mobileData = Interface.GetMobileData(WindowData.PlayerStatus.PlayerId, false)
	if not mobileData then
		return false
	end
	
	return mobileData.IsDead
end

-- [BUG-405] O(1) container objectType cache so unopened containers (e.g. trapped pouch 3705 / wooden boxes) resolve accurately
local _WINDOWUTILS_CONTAINER_OBJTYPES = nil
local function EnsureWindowUtilsContainerObjTypes()
	if _WINDOWUTILS_CONTAINER_OBJTYPES then
		return _WINDOWUTILS_CONTAINER_OBJTYPES
	end
	local tbl = {
		[2472] = true, [2473] = true, [2474] = true, [2475] = true, [2482] = true,
		[3644] = true, [3645] = true, [3646] = true, [3647] = true, [3648] = true, [3649] = true, [3650] = true, [3651] = true,
		[3701] = true, [3702] = true, [3705] = true, [3708] = true, [3709] = true, [3710] = true, [3712] = true,
		[9002] = true, [9003] = true, [11010] = true, [12215] = true,
	}
	if ContainersInfo and type(ContainersInfo.Data) == "table" then
		for _, entry in pairs(ContainersInfo.Data) do
			if type(entry) == "table" and type(entry.ItemsId) == "table" then
				for _, cid in ipairs(entry.ItemsId) do
					local n = tonumber(cid)
					if n and n > 0 then tbl[n] = true end
				end
			end
		end
	end
	_WINDOWUTILS_CONTAINER_OBJTYPES = tbl
	return tbl
end

function IsContainer(id)
	id = tonumber(id) or 0
	if id <= 0 then
		return false
	end
	if IsMobile and IsMobile(id) then
		if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(id) then
			local wasPdReg = (WindowData and WindowData.Paperdoll and WindowData.Paperdoll[id] ~= nil)
			if not wasPdReg and RegisterWindowData and WindowData and WindowData.Paperdoll then
				pcall(RegisterWindowData, WindowData.Paperdoll.Type, id)
			end
			local hasBp = (WindowData and WindowData.Paperdoll and WindowData.Paperdoll[id] and WindowData.Paperdoll[id].backpackId ~= nil)
			if not wasPdReg and UnregisterWindowData and WindowData and WindowData.Paperdoll then
				pcall(UnregisterWindowData, WindowData.Paperdoll.Type, id)
			end
			return hasBp == true
		end
		return false
	end

	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[id] then
		return true
	end

	-- [BUG-405] Check ObjectInfo.objectType for unopened containers (e.g. magic trapped pouch 3705 / wooden boxes / unopened loot bags)
	if WindowData and WindowData.ObjectInfo then
		local wasObjReg = (WindowData.ObjectInfo[id] ~= nil)
		if not wasObjReg and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, id)
		end
		local item = WindowData.ObjectInfo[id]
		local ot = item and tonumber(item.objectType) or 0
		local isCont = (ot > 0 and EnsureWindowUtilsContainerObjTypes()[ot] == true)
		if not isCont and item and ContainerWindow and ContainerWindow.ClassifyItemVisualCategory then
			isCont = (ContainerWindow.ClassifyItemVisualCategory(item, id) == "container")
		end
		if not wasObjReg then
			if Actions and Actions.SafeUnregisterObjectInfo then
				pcall(Actions.SafeUnregisterObjectInfo, id)
			elseif UnregisterWindowData then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, id)
			end
		end
		return isCont
	end

	return false
end

local function tchelper(first, rest)
  return first:upper()..rest:lower()
end


function WindowUtils.Decapitalizing(value)
	if not value then
		return L""
	end
	if (SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_ENU) then
		local str = string.lower(WStringToString(value))
		str = str:gsub("(%a)([%w_']*)", tchelper)

		return StringToWString(str)
	else
		return value
	end
end

function WindowUtils.Commalines(str)
  local t = {}
  local function helper(line) table.insert(t, line) return "" end
  helper((str:gsub("(.-)\n", helper)))
  return t
end

function WindowUtils.ChatPrint(text, channel)
	if (Interface.UseNewChat) then
		local logVal = {text = text, channel = channel, color = ChatSettings.ChannelColors[channel], sourceId = 0, sourceName = "", ignore = false, category = 0, timeStamp = StringToWString(string.format("%02.f", Interface.Clock.h) .. ":" .. string.format("%02.f", Interface.Clock.m) .. ":" .. string.format("%02.f", Interface.Clock.s))}
		table.insert(NewChatWindow.Messages, logVal)
		table.insert(NewChatWindow.Setting.Messages, logVal)
		if (table.getn(NewChatWindow.Setting.Messages) > 200) then
			table.remove(NewChatWindow.Setting.Messages, 1)
		end
		NewChatWindow.UpdateLog()
	else
		PrintWStringToChatWindow(text, channel)
	end
	
end

function WindowUtils.Dec2Hex(nValue)
	if type(nValue) == "string" then
		nValue = String.ToNumber(nValue);
	end
	local nHexVal = string.format("%X", nValue);  -- %X returns uppercase hex, %x gives lowercase letters
	local sHexVal = nHexVal.."";
	return sHexVal;
end

function IsVendor( merchantId )
	if MobilesOnScreen.IsPet(merchantId) then
		return false
	elseif not IsMobile(merchantId) or mobileId == WindowData.PlayerStatus.PlayerId then
		return false
	end
	if not WindowData.ObjectInfo[merchantId] then
		RegisterWindowData(WindowData.ObjectInfo.Type, merchantId)
	end
	local vendor = WindowData.ObjectInfo[merchantId]~= nil and WindowData.ObjectInfo[merchantId].sellContainerId ~= nil
	UnregisterWindowData(WindowData.ObjectInfo.Type, merchantId)
	return vendor
end

function IsBodDealer( mobileId )
	if not mobileId or mobileId == 0 then return false end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId) then
		return false
	elseif (IsMobile and not IsMobile(mobileId)) or (WindowData and WindowData.PlayerStatus and mobileId == WindowData.PlayerStatus.PlayerId) then
		return false
	end
	if not WindowData or not WindowData.MobileName then return false end
	local mobEntry = (Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileName and Artemis.DataStore.GetMobileName(mobileId))
		or WindowData.MobileName[mobileId]
	if not mobEntry and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
		mobEntry = WindowData.MobileName[mobileId]
	end
	if not mobEntry or not mobEntry.MobName or mobEntry.Notoriety == nil then
		return false
	end
	local name = WStringToString(mobEntry.MobName)
	local noto = (tonumber(mobEntry.Notoriety) or 0) + 1
	
	if (name and noto == NameColor.Notoriety.INVULNERABLE) then
		local function GetSkillVal(csvIdx)
			local csv = WindowData.SkillsCSV and WindowData.SkillsCSV[csvIdx]
			local sid = csv and csv.ServerId
			local dyn = sid and WindowData.SkillDynamicData and WindowData.SkillDynamicData[sid]
			return (dyn and tonumber(dyn.RealSkillValue)) or 0
		end
		local black       = GetSkillVal(8)
		local tailor      = GetSkillVal(52)
		local fletcher    = GetSkillVal(20)
		local carpentry   = GetSkillVal(11)
		local tinker      = GetSkillVal(55)
		local cooking     = GetSkillVal(14)
		local alchemy     = GetSkillVal(1)
		local inscription = GetSkillVal(27)
		
		local bodBlack = (string.find(name, "Armourer") or string.find(name, "The Blacksmith") or string.find(name, "The Weaponsmith")) 
		if bodBlack and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			if MapCommon.AreaDescription == "New Haven" then
				bodBlack = false
			else
				bodBlack = true
			end
		end
		local bodTailor = (string.find(name, "Tailor") or string.find(name, "Weaver"))
		if bodTailor and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			bodTailor = false
		end
		local bodFletcher = (string.find(name, "Bowyer"))
		if bodFletcher and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			bodFletcher = false
		end
		local bodCarpenter = (string.find(name, "Carpenter"))
		if bodCarpenter and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			bodCarpenter = false
		end
		local bodTinker = (string.find(name, "Tinker"))
		if bodTinker and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			bodTinker = false
		end
		local bodScribe = (string.find(name, "Scribe"))
		if bodScribe and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			bodScribe = false
		end
		local bodCook = (string.find(name, "Cook") or string.find(name, "Baker") )
		if bodCook and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			bodCook = false
		end
		local bodAlchemist = (string.find(name, "Alchemist"))
		if bodAlchemist and (string.find(name, "Guildmaster") or string.find(name, "Guildmistress") or  string.find(name, "Instructor")) then
			bodAlchemist = false
		end
		if (bodBlack and black > 0) or (bodTailor and tailor > 0) or (bodFletcher and fletcher > 0) or (bodCarpenter and carpentry > 0) or (bodTinker and tinker > 0) or (bodScribe and inscription > 0) or (bodCook and cooking > 0) or (bodAlchemist and alchemy > 0) then
			return true
		end
	end
	return false
end

function IsOldQuestGiver( mobileId )
	if MobilesOnScreen.IsPet(mobileId) then
		return false
	elseif not IsMobile(mobileId) or mobileId == WindowData.PlayerStatus.PlayerId then
		return false
	end
	if not WindowData or not WindowData.MobileName then return false end
	local mobEntry = (Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileName and Artemis.DataStore.GetMobileName(mobileId))
		or WindowData.MobileName[mobileId]
	if not mobEntry and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
		mobEntry = WindowData.MobileName[mobileId]
	end
	if not mobEntry or not mobEntry.MobName or mobEntry.Notoriety == nil then
		return false
	end
	local name = WStringToString(mobEntry.MobName)
	local noto = (tonumber(mobEntry.Notoriety) or 0) + 1
	if (name and noto == NameColor.Notoriety.INVULNERABLE) then
	
			return	string.find(name, "Grizelda The Hag") 
					or string.find(name, "Elwood McCarrin The Well[-]Known Collector")
					or string.find(name, "Alberta Giacco")
					or string.find(name, "Ambitious Solen Queen")
					or string.find(name, "Captain Blackheart The Drunken Pirate")
					or string.find(name, "Gabriel Piete The Renowned Minstrel")
					or string.find(name, "Tomas O'Neerlan The Famed Toymaker")
					or string.find(name, "Zeefzorpul the Imp")
					or string.find(name, "The Solen Matriarch")
					or string.find(name, "The Naturalist")
	end
	return false
end

function IsBanker( mobileId )
	if not mobileId or mobileId == 0 then return false end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId) then
		return false
	elseif (IsMobile and not IsMobile(mobileId)) or (WindowData and WindowData.PlayerStatus and mobileId == WindowData.PlayerStatus.PlayerId) then
		return false
	end
	if not WindowData or not WindowData.MobileName then return false end
	local mobEntry = (Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileName and Artemis.DataStore.GetMobileName(mobileId))
		or WindowData.MobileName[mobileId]
	if not mobEntry and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
		mobEntry = WindowData.MobileName[mobileId]
	end
	if not mobEntry or not mobEntry.MobName or mobEntry.Notoriety == nil then
		return false
	end
	local name = WStringToString(mobEntry.MobName)
	local noto = (tonumber(mobEntry.Notoriety) or 0) + 1
	if (name and noto == NameColor.Notoriety.INVULNERABLE) then
		return string.find(name, "The Banker") or string.find(name, "The Minter") 
	end
	return false
end

function IsPartyMember( mobileId )
	local mid = tonumber(mobileId) or 0
	if mid <= 0 then
		return false
	end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mid) then
		return false
	elseif (IsMobile and not IsMobile(mid)) or (WindowData and WindowData.PlayerStatus and mid == tonumber(WindowData.PlayerStatus.PlayerId)) then
		return false
	end
	if not WindowData or not WindowData.PartyMember then
		return false
	end
	local count = tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS) or 0
	for i = 1, count do
		local entry = WindowData.PartyMember[i]
		if entry and tonumber(entry.memberId) == mid then
			return true
		end
	end
	return false
end

function IsPlayer( mobileId )	
	if MobilesOnScreen.IsPet(mobileId) then		
		return false
	elseif TargetWindow.KnownPlayers[mobileId] ~= nil then		
		return TargetWindow.KnownPlayers[mobileId]
	end
	if not IsMobile(mobileId) or mobileId == WindowData.PlayerStatus.PlayerId then		
		TargetWindow.KnownPlayers[mobileId] = false
		return false
	end
	local mobEntry = (Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileName and Artemis.DataStore.GetMobileName(mobileId))
		or WindowData.MobileName[mobileId]
	if not mobEntry and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
		mobEntry = WindowData.MobileName[mobileId]
	end
	if not mobEntry or not mobEntry.MobName or mobEntry.Notoriety == nil then
		return false
	end
	local name = WStringToString(mobEntry.MobName)
	local noto = (tonumber(mobEntry.Notoriety) or 0) + 1
	local props = ItemProperties.GetObjectPropertiesTid( mobileId, 2, "IsPlayer check" )
	local questTid = (type(props) == "table") and props[1] or props
	if(name == nil or name == "") then
		return false
	end
	if (name and noto == NameColor.Notoriety.INVULNERABLE) then
		TargetWindow.KnownPlayers[mobileId] = false
		return false
	elseif IsVendor( mobileId ) then
		TargetWindow.KnownPlayers[mobileId] = false
		return false
	elseif questTid and ItemPropertiesInfo.QuestGiverTid[questTid] then
		TargetWindow.KnownPlayers[mobileId] = false
		return false
	elseif string.find(name, "The Noble") or string.find(name, "The Miner") or string.find(name, "The Wandering Healer") or string.find(name, "Myrmidex") or string.find(name, "Zipactriotl") or string.find(name, "The Britannian")
		   or string.find(name, "Jukari") or string.find(name, "Kurak") or string.find(name, "Barrab") or string.find(name, "Barako") or string.find(name, "Urali") or string.find(name, "Sakkhra")
		   or string.find(name, "Kotl Automaton") or string.find(name, "Spectral Kotl") then		 
		TargetWindow.KnownPlayers[mobileId] = false
		return false
	else
		local name = CreaturesDB.GetName(WindowData.CurrentTarget.TargetId)
		if CreaturesDB[name] then			
			TargetWindow.KnownPlayers[mobileId] = false
			return false
		else
			local menuItems = ContextMenu.GetMenuItemData()
			if not WindowData.ContextMenu then				
				TargetWindow.KnownPlayers[mobileId] = false
				return false
			end
			if not menuItems or WindowData.ContextMenu.objectId ~= WindowData.CurrentTarget.TargetId then
				TargetWindow.KnownPlayers[mobileId] = false 				
				return false
			end
			for i = 1, #menuItems do
				if menuItems[i].returnCode == 810 then					
					TargetWindow.KnownPlayers[mobileId] = true
					return true
				end
				if menuItems[i].returnCode == 819 then					
					TargetWindow.KnownPlayers[mobileId] = true
					return true
				end
			end
		end
	end
	TargetWindow.KnownPlayers[mobileId] = false
	return false
end

function IsTamable( mobileId )
	if MobilesOnScreen.IsPet(mobileId) then
		return false
	elseif TargetWindow.KnownTamable[mobileId] ~= nil then
		return TargetWindow.KnownTamable[mobileId]
	end
	if not IsMobile(mobileId) or MobilesOnScreen.IsPet(mobileId) then
		TargetWindow.KnownTamable[mobileId] = false
		return false
	end
	local name = CreaturesDB.GetName(WindowData.CurrentTarget.TargetId)
	local props = ItemProperties.GetObjectPropertiesTid( mobileId, nil, "Istamable check" )
	if not props then
		return false
	end
	for i = 1, #props do
		if ItemPropertiesInfo.TamedTid[props[i]] then
			TargetWindow.KnownTamable[mobileId] = false
			return false
		end
	end
	if CreaturesDB[name] then
		TargetWindow.KnownTamable[mobileId] = CreaturesDB[name].tamable
		return CreaturesDB[name].tamable
	else
		local menuItems = ContextMenu.GetMenuItemData()
		if not WindowData.ContextMenu then
			TargetWindow.KnownTamable[mobileId] = false
			return false
		end
		if not menuItems or WindowData.ContextMenu.objectId ~= WindowData.CurrentTarget.TargetId then 
			TargetWindow.KnownTamable[mobileId] = false
			return false
		end
		for i = 1, #menuItems do
			if menuItems[i].returnCode == 301 then
				TargetWindow.KnownTamable[mobileId] = true
				return true
			end
		end
	end
	TargetWindow.KnownTamable[mobileId] = false
	return false
end

function IsQuestGiver( mobileId )
	local props = ItemProperties.GetObjectPropertiesTid( mobileId, 2, "Isquestgiver check" )
	local questTid = (type(props) == "table") and props[1] or props
	if MobilesOnScreen.IsPet(mobileId) then
		return false
	elseif questTid and ItemPropertiesInfo.QuestGiverTid[questTid] then
		return true
	end
	return false
end

function IsMobileVisible(mobileId)
	return GetDistanceFromPlayer(mobileId) < 22
end


function PlayerIsOnWater()
	local currTerrain = LuaGetTerrainType(WindowData.PlayerLocation.x, WindowData.PlayerLocation.y)
	if currTerrain == 5 or currTerrain == 52 then
		return true
	end
	return false
end

function IsRiding()
	if Interface and Interface.IsShuttingDown then
		return false
	end
	if not WindowData or not WindowData.PlayerEquipmentSlot or not EquipmentData then
		return false
	end
	local pid = WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
	if pid <= 0 then
		return false
	end
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.InspectMountState then
		local okDiag, diag = pcall(Artemis.MacroStudio.InspectMountState, nil, nil)
		if okDiag and type(diag) == "table" then
			if diag.mounted then
				return (diag.slot25Id and diag.slot25Id > 0) and diag.slot25Id or true
			else
				if WindowData then WindowData.MountedObjId = 0 end
				return false
			end
		end
	end
	local eqPos = EquipmentData.EQPOS_RIDING or 25
	local slotType = WindowData.PlayerEquipmentSlot.Type
	local hadSlot = (WindowData.PlayerEquipmentSlot[eqPos] ~= nil)
	if UnregisterWindowData then
		local guard = 0
		while WindowData.PlayerEquipmentSlot[eqPos] ~= nil and guard < 16 do
			guard = guard + 1
			pcall(UnregisterWindowData, slotType, eqPos)
		end
		if guard == 0 then
			pcall(UnregisterWindowData, slotType, eqPos)
		end
	end
	if RegisterWindowData then
		pcall(RegisterWindowData, slotType, eqPos)
	end
	local ridingPet = WindowData.PlayerEquipmentSlot[eqPos]
	if not hadSlot and UnregisterWindowData then
		pcall(UnregisterWindowData, slotType, eqPos)
	end
	local objId   = ridingPet and tonumber(ridingPet.objectId) or 0
	local objType = ridingPet and tonumber(ridingPet.objectType) or 0
	if objId > 0 and objType > 0 then
		if IsHealthBarEnabled then
			local okHb, hb = pcall(IsHealthBarEnabled, objId)
			if okHb and hb == false then
				if WindowData then WindowData.MountedObjId = 0 end
				return false
			end
		end
		return objId
	else
		if WindowData then
			WindowData.MountedObjId = 0
		end
		return false
	end
end

function HasAccessibleInventory(mobileId)
	local mobileData = Interface.GetMobileData(mobileId, true)
	if MobilesOnScreen.IsPet(mobileId) and not mobileData.IsDead then
		local backpackId = 0
		if WindowData.Paperdoll[mobileId] then
			backpackId = WindowData.Paperdoll[mobileId].backpackId
		else
			RegisterWindowData(WindowData.Paperdoll.Type, mobileId)
			if WindowData.Paperdoll[mobileId] then
				backpackId = WindowData.Paperdoll[mobileId].backpackId
			end
			UnregisterWindowData(WindowData.Paperdoll.Type, mobileId)
		end
		--Debug.Print("HasAccessibleInventory(mobileId)")
		if backpackId and backpackId ~= 0 then
			local removeOnComplete = false
			if not WindowData.ContainerWindow[backpackId] then
				RegisterWindowData(WindowData.ContainerWindow.Type, backpackId)
				removeOnComplete = true				
			end			
			if WindowData.ContainerWindow[backpackId] and WindowData.ContainerWindow[backpackId].containerName == L"Backpack" then
				if ContainerWindow.OpenContainers[backpackId] == nil and removeOnComplete then
					UnregisterWindowData(WindowData.ContainerWindow.Type, backpackId)
				end
				return true
			end	
			if ContainerWindow.OpenContainers[backpackId] == nil and removeOnComplete then
				UnregisterWindowData(WindowData.ContainerWindow.Type, backpackId)
			end		
		end

	end
	return false
end

function IsPlayerParalyzed()
	
	return BuffDebuff.BuffWindowId[1037]
end

function IsPlayerInvisible()
	
	return BuffDebuff.BuffWindowId[1036] or BuffDebuff.BuffWindowId[1012]
end

function WindowUtils.DrawObjectIcon(objectType, hueId, elementIcon, w, h, scl)
	if not w or not h then
		w, h = WindowGetDimensions(elementIcon)
	end
	local name, x, y, scale, newWidth, newHeight = RequestTileArt(objectType,w,h)
	
	WindowSetDimensions(elementIcon, newWidth, newHeight)	
	DynamicImageSetTextureDimensions(elementIcon, newWidth, newHeight)
	DynamicImageSetTexture(elementIcon, name, x, y )
	
	DynamicImageSetCustomShader(elementIcon, "UOSpriteUIShader", {hueId, objectType})
	if scl then
		scale = scl
	end
	
	DynamicImageSetTextureScale(elementIcon, scale)
	local hueR,hueG,hueB,hueA = HueRGBAValue(hueId)
	WindowSetTintColor(elementIcon, hueR,hueG,hueB )
	WindowSetAlpha(elementIcon,hueA/255)	
end