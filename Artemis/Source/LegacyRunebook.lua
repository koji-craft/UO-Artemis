----------------------------------------------------------------
-- Global Variables
----------------------------------------------------------------

Interface = Interface or {}
Interface.OnCloseCallBack = Interface.OnCloseCallBack or {}

----------------------------------------------------------------
-- Local Variables
----------------------------------------------------------------
LegacyRunebook = {}
LegacyRunebook.knownWindows = {}
LegacyRunebook.selectRuneType = {}
LegacyRunebook.PendingMoveSelection = nil
LegacyRunebook.NumActiveRunes = {}

LegacyRunebook.NUM_DEFAULT_LABELS = 10
LegacyRunebook.CHARGE_LABEL = 11
-- Entries 8-10 are the organize-mode buttons (RenameRune/MoveUp/MoveDown).
LegacyRunebook.KeymapTID = { 1011299, 1011298, 1077594, 1077595, 1062723, 1062724, 1011300, 1165802, 1165803, 1165804, 1011296 }
LegacyRunebook.TID_LegacyRunebook = 1028901
LegacyRunebook.KeymapLabel = { "RenameBook", "DropRune", "Recall", "RecallSpell", "GateTravel", "Sacred", "SetDefault", "RenameRune", "MoveUp", "MoveDown", "Charges" }

-- Server closeIds are ButtonIdLoc[n] + (1-based selected rune index):
-- rename rune = 400..415, move up = 500..515, move down = 600..615,
-- matching the new closeId ranges added to the server runebook script.
LegacyRunebook.ButtonIdLoc = {9, 199, 9, 49, 99, 74, 299, 399, 499, 599}
LegacyRunebook.Hues = { malas = 1102, trammel = 10, tokuno = 1154, felucca = 81, termer = 1645 }
LegacyRunebook.RuneColor = {purple = "LegacyPurpleRuneTemplate", torquoise = "LegacyTorquoiseRuneTemplate", gray = "LegacyGrayRuneTemplate", green = "LegacyGreenRuneTemplate", brown = "LegacyBrownRuneTemplate"}
LegacyRunebook.LegacyLabelColors = { malas={ r=146, g=73, b=0 }, trammel={ r=73, g=0, b=146 }, tokuno={ r=0, g=50, b=0 }, felucca={ r=10, g=90, b=90 }, termer={ r=0, g=109, b=219 } }

LegacyRunebook.DefaultNum = {}
LegacyRunebook.DefaultNum.RENAME_BOOK = 1
LegacyRunebook.DefaultNum.DROP_RUNE   = 2
LegacyRunebook.DefaultNum.RECALL      = 3
LegacyRunebook.DefaultNum.GATE_TRAVEL = 4
LegacyRunebook.DefaultNum.SACRED      = 5
LegacyRunebook.DefaultNum.SET_DEFAULT = 6
LegacyRunebook.DefaultNum.RENAME_RUNE = 8
LegacyRunebook.DefaultNum.MOVE_UP     = 9
LegacyRunebook.DefaultNum.MOVE_DOWN   = 10

-- Local Defaults for button matching to data from server
local NUM_LegacyRunebook_PAGE_END = 16
local NUM_ADD_STRING = 2
local COORDS_START_STRING = 24

LegacyRunebook.CHARGES_STRING = 19
LegacyRunebook.MAXCHARGES_STRING = 20

LegacyRunebook.SelectItemLabel = { r=200, g=0, b=0, a=255} -- Orange (Selected rune)
LegacyRunebook.DefaultItemLabel = { r=50, g=50, b=0, a=255} -- bottom label color
LegacyRunebook.BlackItemLabel = { r=25, g=25, b=0, a=255} -- Black (rune coords color)
LegacyRunebook.DefaultRuneLabel = { r=250, g=50, b=0, a=255} -- bottom label color
LegacyRunebook.DisabledAlpha = 0.5
LegacyRunebook.EnableAlpha = 1

local function GetTempSkillValue(serverSkillId)
	if not WindowData or not WindowData.SkillDynamicData then
		return 0
	end
	if not WindowData.SkillDynamicData[serverSkillId] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, serverSkillId)
	end
	local s = WindowData.SkillDynamicData[serverSkillId]
	return (s and tonumber(s.TempSkillValue)) or 0
end

----------------------------------------------------------------
-- LegacyRunebook Functions
----------------------------------------------------------------
function LegacyRunebook.CreateRuneButton(parent, number, color)
	local index = number
	local runeButtonName = parent.."RuneButton"..tostring(index)
	local buttonName = parent.."RuneButton"..tostring(index).."Icon"
	local colorTemplate
	
	if( color == LegacyRunebook.Hues.trammel) then
		colorTemplate = LegacyRunebook.RuneColor.purple
	elseif( color == LegacyRunebook.Hues.felucca) then
		colorTemplate = LegacyRunebook.RuneColor.torquoise
	elseif( color == LegacyRunebook.Hues.malas) then
		colorTemplate = LegacyRunebook.RuneColor.gray
	elseif (color == LegacyRunebook.Hues.tokuno) then
		colorTemplate = LegacyRunebook.RuneColor.green
	else
		colorTemplate = LegacyRunebook.RuneColor.brown
	end
	
	CreateWindowFromTemplate(runeButtonName, colorTemplate, parent)
	ButtonSetStayDownFlag(buttonName,true)
	WindowSetId(buttonName, index)
	WindowSetId(runeButtonName, index)
	
	if ( index == 1 ) then
		WindowAddAnchor(runeButtonName, "topleft", parent.."First", "topleft", 15, 20)
	elseif ( index == 9 )then
		WindowAddAnchor(runeButtonName, "topleft", parent.."Second", "topleft", 15, 20)
	else
		WindowAddAnchor(runeButtonName, "bottomleft", parent.."RuneButton"..index-1, "topleft", 0, 0)
	end
end

function LegacyRunebook.CreateRuneWindows(data)
	local self = data
	local color = 0
	local windowName = self.windowName
	local flagEmptyStart = false

	for index = 1, LegacyRunebook.NumActiveRunes[windowName] do
		local buttonName = windowName.."RuneButton"..tostring(index).."Icon"
		local labelName = windowName.."RuneButton"..tostring(index).."Name"
		local textString = self.stringData[NUM_ADD_STRING+index] or L""
		local text = WStringToString(textString)
		if GenericGump and GenericGump.DecodeUtf8WString and type(textString) == "wstring" then
			textString = GenericGump.DecodeUtf8WString(textString)
		end
		color = self.textHueData[index]
		LegacyRunebook.CreateRuneButton(windowName, index, color)	
		
		local labelColor = LegacyRunebook.DefaultItemLabel
		if( color == LegacyRunebook.Hues.trammel) then
			labelColor = LegacyRunebook.LegacyLabelColors.trammel
		elseif( color == LegacyRunebook.Hues.felucca) then
			labelColor = LegacyRunebook.LegacyLabelColors.felucca
		elseif( color == LegacyRunebook.Hues.malas) then
			labelColor = LegacyRunebook.LegacyLabelColors.malas
		elseif (color == LegacyRunebook.Hues.tokuno) then
			labelColor = LegacyRunebook.LegacyLabelColors.tokuno            
		elseif(color == LegacyRunebook.Hues.termer) then
			labelColor = LegacyRunebook.LegacyLabelColors.termer     
		end
		
		LabelSetText( labelName, L""..textString)
		LabelSetTextColor( labelName, labelColor.r, labelColor.g, labelColor.b )

		if(text == "Empty") then
			ButtonSetDisabledFlag( buttonName, true )
			if(flagEmptyStart == false) then
				LegacyRunebook.NumActiveRunes[windowName] = index - 1
			end
			flagEmptyStart = true
		end
		color = 2
	end	
	WindowAssignFocus(windowName, true)	
end

function LegacyRunebook.ResetRuneDefaultIconText(data)
	local self = data
	
	local windowName = self.windowName
	for index = 1, LegacyRunebook.NumActiveRunes[windowName] do
		local labelName = windowName.."RuneButton"..tostring(index).."Name"

		local color = self.textHueData[index]
		local labelColor = LegacyRunebook.DefaultItemLabel
		if( color == LegacyRunebook.Hues.trammel) then
			labelColor = LegacyRunebook.LegacyLabelColors.trammel
		elseif( color == LegacyRunebook.Hues.felucca) then
			labelColor = LegacyRunebook.LegacyLabelColors.felucca
		elseif( color == LegacyRunebook.Hues.malas) then
			labelColor = LegacyRunebook.LegacyLabelColors.malas
		elseif (color == LegacyRunebook.Hues.tokuno) then
			labelColor = LegacyRunebook.LegacyLabelColors.tokuno
		elseif (color == LegacyRunebook.Hues.termer) then
			labelColor = LegacyRunebook.LegacyLabelColors.termer
		end
		LabelSetTextColor( labelName, labelColor.r, labelColor.g, labelColor.b )
	end
end

function LegacyRunebook.EnableDefaultButtons(windowName)
	local buttonName = windowName.."CoordsIcon"
	ButtonSetDisabledFlag( buttonName, false )
	
	for i = 2, LegacyRunebook.NUM_DEFAULT_LABELS do
		buttonName = windowName..LegacyRunebook.KeymapLabel[i].."Icon"
		local labelName = windowName..LegacyRunebook.KeymapLabel[i]		
		ButtonSetDisabledFlag( buttonName, false )
		WindowSetFontAlpha( labelName, LegacyRunebook.EnableAlpha )
	end
end

function LegacyRunebook.DisableDefaultButtons(windowName)
	local buttonName = windowName..LegacyRunebook.KeymapLabel[LegacyRunebook.DefaultNum.RENAME_BOOK].."Icon"
	ButtonSetPressedFlag( buttonName, false )
	
	--Set the Coords Texture to the disabled texture
	buttonName = windowName.."CoordsIcon"
	ButtonSetDisabledFlag( buttonName, true )
	
	for i = 2, LegacyRunebook.NUM_DEFAULT_LABELS do
		buttonName = windowName..LegacyRunebook.KeymapLabel[i].."Icon"
		local labelName = windowName..LegacyRunebook.KeymapLabel[i]
		ButtonSetDisabledFlag( buttonName, true )
		ButtonSetPressedFlag( buttonName, false )
		WindowSetFontAlpha( labelName, LegacyRunebook.DisabledAlpha )
	end
end

function LegacyRunebook.SelectedRuneLocation(windowData, runeNum)
	local self = windowData
	local windowName = self.windowName
	
	LegacyRunebook.selectRuneType[windowName] = runeNum
			
	for index = 1, NUM_LegacyRunebook_PAGE_END do
		local buttonName = windowName.."RuneButton"..tostring(index).."Icon"
		ButtonSetPressedFlag( buttonName, LegacyRunebook.selectRuneType[windowName] == index )
	end
end

-- labels for bottom menu and rename LegacyRunebook
function LegacyRunebook.ResetDefaultIconText(data)
	local self = data
	local windowName = self.windowName

	--Name is called differently for charges
	local labelName = windowName..LegacyRunebook.KeymapLabel[LegacyRunebook.CHARGE_LABEL]
	local numCharges = self.stringData[LegacyRunebook.CHARGES_STRING] or L"0"
	local maxCharges = self.stringData[LegacyRunebook.MAXCHARGES_STRING] or L"0"
	LabelSetText( labelName, L""..GetStringFromTid(LegacyRunebook.KeymapTID[LegacyRunebook.CHARGE_LABEL])..numCharges..L"/"..maxCharges)
	LabelSetTextColor( labelName, LegacyRunebook.DefaultItemLabel.r, LegacyRunebook.DefaultItemLabel.g, LegacyRunebook.DefaultItemLabel.b )

	local magerySkillId = (HealthBarManager and HealthBarManager.SpellSchools and HealthBarManager.SpellSchools.MAGERY) or 25
	local chivalrySkillId = (HealthBarManager and HealthBarManager.SpellSchools and HealthBarManager.SpellSchools.CHIVALRY) or 51
	local mageryTemp = GetTempSkillValue(magerySkillId)
	local chivalryTemp = GetTempSkillValue(chivalrySkillId)

	for i = 1, LegacyRunebook.NUM_DEFAULT_LABELS do
		local currButtonName = windowName..LegacyRunebook.KeymapLabel[i]
		local buttonName = windowName..LegacyRunebook.KeymapLabel[i].."Icon"
		labelName = windowName..LegacyRunebook.KeymapLabel[i].."Name"
		WindowSetId(currButtonName, i)
		WindowSetId(buttonName, i)
		LabelSetText( labelName, L""..GetStringFromTid(LegacyRunebook.KeymapTID[i]))
		LabelSetTextColor( labelName, LegacyRunebook.DefaultItemLabel.r, LegacyRunebook.DefaultItemLabel.g, LegacyRunebook.DefaultItemLabel.b )
		LegacyRunebook.DisableDefaultButtons(windowName)
		WindowSetShowing(windowName..LegacyRunebook.KeymapLabel[i], true)
		
		if (mageryTemp >= 660 and LegacyRunebook.KeymapLabel[i] == "GateTravel" ) then
			WindowSetShowing(windowName..LegacyRunebook.KeymapLabel[i], true)
		elseif (mageryTemp < 660 and LegacyRunebook.KeymapLabel[i] == "GateTravel" ) then
			WindowSetShowing(windowName..LegacyRunebook.KeymapLabel[i], false)
		end
		
		if (chivalryTemp >= 150 and LegacyRunebook.KeymapLabel[i] == "Sacred" ) then
			WindowSetShowing(windowName..LegacyRunebook.KeymapLabel[i], true)
		elseif (chivalryTemp < 150 and LegacyRunebook.KeymapLabel[i] == "Sacred" ) then
			WindowSetShowing(windowName..LegacyRunebook.KeymapLabel[i], false)
		end
		
		local numC = tonumber(numCharges) or 0
		if(numC > 0 and LegacyRunebook.KeymapLabel[i] == "Recall" ) then
			WindowSetShowing(windowName..LegacyRunebook.KeymapLabel[i], true)
		elseif(numC <= 0 and LegacyRunebook.KeymapLabel[i] == "Recall" ) then
			WindowSetShowing(windowName..LegacyRunebook.KeymapLabel[i], false)
		end
	end
end

-- OnInitialize Handler
function LegacyRunebook.Initialize()
	local self = {}
	if(UO_GenericGump.retrieveWindowData( self )) then	
		--Set my LegacyRunebook data to use later
		LegacyRunebook.knownWindows[self.windowName] = self
		local windowName = self.windowName
		LegacyRunebook.NumActiveRunes[windowName] = NUM_LegacyRunebook_PAGE_END
		LegacyRunebook.ResetDefaultIconText(self)
		LegacyRunebook.CreateRuneWindows(self)

		local locWindowName = windowName.."Location"
		WindowSetShowing(locWindowName, false)
		
		WindowSetScale(WindowUtils.GetActiveDialog(), 0.88)
		Interface.OnCloseCallBack[self.windowName] = GGManager.destroyActiveWindow
		WindowSetShowing(windowName .. "Chrome", false)
		GGManager.registerWindow(self.windowName, self)
		self.broadcastHasBeenSent = false 

		-- Restore the selection left pending by a rune move so the moved rune stays highlighted
		local pending = LegacyRunebook.PendingMoveSelection
		LegacyRunebook.PendingMoveSelection = nil
		if( pending ~= nil ) then
			if( pending >= 1 and pending <= LegacyRunebook.NumActiveRunes[windowName] ) then
				LegacyRunebook.ResetRuneDefaultIconText(self)
				LegacyRunebook.SelectedRuneLocation(self, pending)
				LegacyRunebook.CurrentSelection = pending
				LegacyRunebook.UpdateCoordTextandLoc(self)
				LegacyRunebook.EnableDefaultButtons(windowName)
				local selLabelName = windowName.."RuneButton"..tostring(pending).."Name"
				LabelSetTextColor( selLabelName, LegacyRunebook.SelectItemLabel.r, LegacyRunebook.SelectItemLabel.g, LegacyRunebook.SelectItemLabel.b )
			end
		end

		if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OpenRunebook then
			pcall(Artemis.RunebookManager.OpenRunebook, self)
		end
	end
end

function LegacyRunebook.ResetData(windowName)
	LegacyRunebook.knownWindows[windowName] = nil
	LegacyRunebook.selectRuneType[windowName] = nil
	LegacyRunebook.NumActiveRunes[windowName] = nil
end

function LegacyRunebook.DestroyWindow(myWindowName)
	LegacyRunebook.ResetData(myWindowName)
	GGManager.destroyWindow( myWindowName, GGManager.DONT_DELETE_DATA_YET )
end
	
function LegacyRunebook.Shutdown()
	local windowName = SystemData.ActiveWindow.name
	local self = LegacyRunebook.knownWindows[windowName]
	
	if self ~= nil and self.broadcastHasBeenSent == false then
		--Returns 0 to close the window and do nothing
		UO_GenericGump.broadcastButtonPress( 0, self )
		self.broadcastHasBeenSent = true
	end
	
	LegacyRunebook.ResetData(windowName)
	if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnLegacyRunebookClosed then
		pcall(Artemis.RunebookManager.OnLegacyRunebookClosed, windowName)
	end
	--Save actual Position GG Manger has a bug and is not saving it
	WindowUtils.SaveWindowPosition(windowName, false, "LEGACY_Runebook_GUMP")
	GGManager.unregisterActiveWindow()
end

function LegacyRunebook.UpdateCoordTextandLoc(runeData)
	local self = runeData

	local windowName = self.windowName
	local selectedRune = LegacyRunebook.selectRuneType[windowName]
	local coordName = windowName.."CoordsName"
	local coordsNum 
	-- If selected Rune is the first rune, do not add two to get the coord data
	if(selectedRune == 1) then
		coordsNum = COORDS_START_STRING 
	else
		coordsNum = selectedRune + COORDS_START_STRING - 1
	end
	local coordText = self.stringData[coordsNum] or L""
	LabelSetText(coordName, coordText)
	LabelSetTextColor( coordName, LegacyRunebook.BlackItemLabel.r, LegacyRunebook.BlackItemLabel.g, LegacyRunebook.BlackItemLabel.b )
	
	--Show the text of the selected rune location
	local locWindowName = windowName.."Location"
	local locName = locWindowName.."Name"
	local labelName = windowName.."RuneButton"..tostring(selectedRune).."Name"
	local locText = self.stringData[NUM_ADD_STRING+selectedRune]
	if( locText == nil or locText == L"" ) then
		locText = LabelGetText(labelName)
	end
	if( GenericGump and GenericGump.DecodeUtf8WString and type(locText) == "wstring" ) then
		locText = GenericGump.DecodeUtf8WString(locText)
	end
	LabelSetText(locName, L""..locText)
	LabelSetTextColor( locName, 10, 10, 0)  -- color for selected rune text
	WindowSetShowing(locWindowName, true)
end

function LegacyRunebook.OnRuneClicked()
	local windowName = WindowUtils.GetActiveDialog()
	local buttonNum = WindowGetId(SystemData.ActiveWindow.name)
	local self = LegacyRunebook.knownWindows[windowName]
	
	if(self) then
		local windowName = self.windowName
		if( buttonNum <= LegacyRunebook.NumActiveRunes[windowName] )then
			LegacyRunebook.ResetRuneDefaultIconText(self)
			LegacyRunebook.SelectedRuneLocation(self, buttonNum)
			LegacyRunebook.CurrentSelection = buttonNum
			LegacyRunebook.UpdateCoordTextandLoc(self)
			LegacyRunebook.EnableDefaultButtons(windowName)
			local labelName = windowName.."RuneButton"..tostring(buttonNum).."Name"
			LabelSetTextColor( labelName, LegacyRunebook.SelectItemLabel.r, LegacyRunebook.SelectItemLabel.g, LegacyRunebook.SelectItemLabel.b )
		end
	end
end

LegacyRunebook.CurrentSelection = 0

function LegacyRunebook.OnKeyTab()
	local windowName = WindowUtils.GetActiveDialog()
	local numRunes = tonumber(LegacyRunebook.NumActiveRunes[windowName]) or 0
	if numRunes <= 0 then
		return
	end
	local buttonNum = LegacyRunebook.CurrentSelection + 1
	 
	if LegacyRunebook.CurrentSelection < 0 or LegacyRunebook.CurrentSelection >= numRunes then
		buttonNum = 1
	end
	LegacyRunebook.CurrentSelection = buttonNum
	
	local self = LegacyRunebook.knownWindows[windowName]
	if not self then
		return
	end
	
	LegacyRunebook.ResetRuneDefaultIconText(self)
	LegacyRunebook.SelectedRuneLocation(self, buttonNum)
	LegacyRunebook.CurrentSelection = buttonNum
	LegacyRunebook.UpdateCoordTextandLoc(self)
	LegacyRunebook.EnableDefaultButtons(windowName)
	local labelName = windowName.."RuneButton"..tostring(buttonNum).."Name"
	LabelSetTextColor( labelName, LegacyRunebook.SelectItemLabel.r, LegacyRunebook.SelectItemLabel.g, LegacyRunebook.SelectItemLabel.b )
end

function LegacyRunebook.OnKeyEnter()
	-- No-op handler for OnKeyEnter registered in LegacyRunebook.xml
end

function LegacyRunebook.SendServerButtonInfo(buttonNumber, runeData)
	--set default buttonId to zero
	local LegacyRunebookButtonId = 0
	
	if( buttonNumber == LegacyRunebook.DefaultNum.RENAME_BOOK ) then
		if (LegacyRunebook.ButtonIdLoc[buttonNumber] < runeData.buttonCount ) then
			LegacyRunebookButtonId = runeData.buttonIDs[LegacyRunebook.ButtonIdLoc[buttonNumber]]
		end  
	else
		LegacyRunebookButtonId = LegacyRunebook.ButtonIdLoc[buttonNumber] + (LegacyRunebook.selectRuneType[runeData.windowName] or 0)
	end
	
	if GameData and GameData.UseRequests then
		if buttonNumber == 3 then -- recall (charge)
			GameData.UseRequests.UseSpellcast = 32
		elseif buttonNumber == 4 then -- recall
			GameData.UseRequests.UseSpellcast = 32
		elseif buttonNumber == 5 then -- gate travel
			GameData.UseRequests.UseSpellcast = 52
		elseif buttonNumber == 6 then -- sacred journey
			GameData.UseRequests.UseSpellcast = 210
		end
	end
	if Interface and Interface.SpellUseRequest then
		pcall(Interface.SpellUseRequest)
	end
	
	local windowName = runeData.windowName

	LegacyRunebook.PendingMoveSelection = nil
	if( LegacyRunebook.selectRuneType[windowName] ~= nil ) then
		local curSel = LegacyRunebook.selectRuneType[windowName]
		local numRunes = LegacyRunebook.NumActiveRunes[windowName]
		if( buttonNumber == LegacyRunebook.DefaultNum.MOVE_UP ) then
			local target = curSel - 1
			if( target < 1 ) then target = 1 end
			LegacyRunebook.PendingMoveSelection = target
		elseif( buttonNumber == LegacyRunebook.DefaultNum.MOVE_DOWN ) then
			local target = curSel + 1
			if( target > numRunes ) then target = numRunes end
			LegacyRunebook.PendingMoveSelection = target
		end
	end

	UO_GenericGump.broadcastButtonPress( LegacyRunebookButtonId, runeData )
	runeData.broadcastHasBeenSent = true
	
	LegacyRunebook.DestroyWindow(windowName)
end

function LegacyRunebook.OnDefaultClicked()
	local currWindow = WindowUtils.GetActiveDialog()
	local buttonNum = WindowGetId(SystemData.ActiveWindow.name)
	local self = LegacyRunebook.knownWindows[currWindow]
	
	if(self) then
		local windowName = self.windowName
		if((LegacyRunebook.selectRuneType[windowName] ~= nil) or (buttonNum == LegacyRunebook.DefaultNum.RENAME_BOOK)) then
			LegacyRunebook.ResetDefaultIconText(self)
			
			local buttonName = windowName..LegacyRunebook.KeymapLabel[buttonNum].."Icon"
			local labelName = windowName..LegacyRunebook.KeymapLabel[buttonNum].."Name"
			ButtonSetPressedFlag( buttonName, true )
			LabelSetTextColor( labelName, LegacyRunebook.SelectItemLabel.r, LegacyRunebook.SelectItemLabel.g, LegacyRunebook.SelectItemLabel.b )
			--Drop Rune only when it is ok
			if (buttonNum == LegacyRunebook.DefaultNum.DROP_RUNE) then
				local okayButton = { textTid=UO_StandardDialog.TID_OKAY, callback=function() LegacyRunebook.SendServerButtonInfo(buttonNum, self) end }
				local cancelButton = { textTid=UO_StandardDialog.TID_CANCEL, callback=function() LegacyRunebook.ResetRuneDefaultIconText(self); LabelSetTextColor( labelName, LegacyRunebook.DefaultItemLabel.r, LegacyRunebook.DefaultItemLabel.b and LegacyRunebook.DefaultItemLabel.g or 50, LegacyRunebook.DefaultItemLabel.b ) end }
				local DestroyConfirmWindow = 
				{
					windowName = "DropRune"..currWindow,
					title = GetStringFromTid(1011298),
					body = GetStringFromTid(1155404),
					buttons = { okayButton, cancelButton }
				}
				UO_StandardDialog.CreateDialog(DestroyConfirmWindow)
				
				ButtonSetPressedFlag( buttonName, false )
			else
				LegacyRunebook.ResetDefaultIconText(self)
				LegacyRunebook.SendServerButtonInfo(buttonNum, self)
			end
		end
	end
end
