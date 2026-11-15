----------------------------------------------------------------
-- Global Variables
----------------------------------------------------------------

GGManager = 
{
	NumOfGumps = 0,
	
	-- map of windowNames to dynamic windowData
	knownWindows = { },
	
	-- functions to be called before creating the window
	-- templates can register a function by callig GGManager.registerOnCreateCallback() during static initialization 
	--
	-- if the callback returns TRUE then a new window will not be created
	-- this can be used to avoid opening a window if it's already open
	--
	onCreateCallback = {},
}

----------------------------------------------------------------
-- Local Variables
----------------------------------------------------------------

GGManager.DISPLAY_GUMPNOTFOUND = false
GGManager.ASK_BETA_TESTERS_FOR_HELP = true
GGManager.TELL_BETA_TESTERS_WE_KNOW = true

-- constants for Text IDs for localized strings
-- BE SURE TO CALL GGManager.translateTID() ON THESE WHEN YOU USE THEM
GGManager.OKAY_TID   = 1011036
GGManager.CANCEL_TID = 1011012
GGManager.ACCEPT_TID = 1013076
GGManager.REFUSE_TID = 1013077
GGManager.RESIGN_TID = 3006115
GGManager.QUIT_TID   = 3000100
GGManager.CLOSE_TID	 = 1060675
GGManager.BACK_TID	 = 1011447

-- constant to be returned back from a callback
GGManager.NEW_GUMP_HAS_BEEN_HANDLED = true

-- constants to be passed to GGManager.destroyWindow or GGManager.destroyActiveWindow
GGManager.DELETE_DATA = true
GGManager.DONT_DELETE_DATA_YET = false

----------------------------------------------------------------
-- Generic Gump Manager Functions
----------------------------------------------------------------

function GGManager.Initialize()
	WindowRegisterEventHandler( "Root", SystemData.Events.GG_ARRIVED, "GGManager.GGArrived")
	WindowRegisterEventHandler( "Root", SystemData.Events.GG_CLOSE, "GGManager.GGClose")
	WindowRegisterEventHandler( "Root", SystemData.Events.GG_DATA_READY, "GGManager.GGParseData")
	GGManager.WindowName = {}
	GGManager.GumpName = {}
	
	GGManager.WindowPositionGroup = {}

	GGManager.WindowName[90009]			= "FACTION_HORSEVENDOR"
	GGManager.WindowName[4294967296]	= "FACTION_ITEM"
	GGManager.WindowName[400]			= "FACTION_MASTERSTONE"
	GGManager.WindowName[9000]			= "FACTION_FACTIONSTONE"
	GGManager.WindowName[305]			= "FACTION_SHERIFF"
	GGManager.WindowName[306]			= "FACTION_FINANCE"
	GGManager.WindowName[29842]			= "GUMP_PLANT"
	GGManager.WindowName[29582]			= "GUMP_EMPTYBOWL"
	GGManager.WindowName[22222]			= "GUMP_PLANTREPRODUCTION"
	GGManager.WindowName[42422]			= "masterTwoButton"
	GGManager.WindowName[650]			= "FACTION_VOTE"
	GGManager.WindowName[651]			= "FACTION_ELECTION"
	GGManager.WindowName[660]			= "GUMP_FORTUNE_OFFER"
	GGManager.WindowName[9045]			= "GUMP_FORTUNE_TELLER"
	GGManager.WindowName[9046]			= "GUMP_FORTUNE"
	GGManager.WindowName[17000]			= "GUMP_COMCOLLECTION"
	GGManager.WindowName[17001]			= "GUMP_CONFIRMPIC"
	
	GGManager.WindowName[0] = "GG_Test_Center_Info_0"
	GGManager.WindowName[999002] = "GG_Test_Center_Info_0"
	GGManager.WindowName[999005] = "OneButtonDialog"

	GGManager.WindowName[9030] = "TwoButtonDialog_Short"

	GGManager.WindowName[999034] = "GUMP_HOLIDAY_TREE_PLACEMENT"
	GGManager.WindowName[999023] = "GUMP_HAIR_STYLE_COUPON"
	GGManager.WindowName[9051] = "GUMP_STATUE_MAKER"
	GGManager.WindowName[18001]	= "GUMP_AQUARIUM_CONTENTS"
	GGManager.WindowName[9052] = "GUMP_STATUE_PLINTH_PLAQUE"
	GGManager.WindowName[10017] = "GUMP_WARNING_SACRIFICE"
	GGManager.WindowName[9008] = "GUMP_HOUSE_BULLETINBOARD"
	GGManager.WindowName[999018] = "GUMP_THIEF_DISGUISE_KIT"
	GGManager.WindowName[999020] = "GUMP_TEST_GUMP"
	GGManager.WindowName[681] = "GUMP_RENTAL_CONTRACT"
	GGManager.WindowName[453] = "GUMP_VR_SELECT"
	GGManager.WindowName[683] = "GUMP_VENDORBARBIE_MAIN"
	GGManager.WindowName[200001] = "GUMP_TRANSFER_SHARD_LIST"
	GGManager.WindowName[999013] = "GUMP_TRANSFER_INFO"
	GGManager.WindowName[100001] = "GUMP_TRANSFER_WARNING"
	GGManager.WindowName[675] = "GUMP_PROMO_7TH_CONFIRM"
	GGManager.WindowName[452] = "TwoButtonDialog_Short"
	GGManager.WindowName[454] = "GUMP_VR_CONFIRM"
	GGManager.WindowName[9013] = "TwoButtonDialog_Short"
	GGManager.WindowName[679] = "GUMP_PROMO_NAMECHANGE_CONFIRM"
	GGManager.WindowName[300001] = "GUMP_TRANSFER_DISPLAY_ITEMS"
	GGManager.WindowName[9016] = "OneButtonDialog_Short"
	GGManager.WindowName[9018] = "GUMP_ADVANCED_CHAR_ERROR"
	GGManager.WindowName[9017] = "TwoButtonDialog_Short"
	GGManager.WindowName[653] = "GUMP_YOUNG_DEATH"
	GGManager.WindowName[474] = "GUMP_TCHEST_REMOVE_WARNING"
	GGManager.WindowName[682] = "GUMP_EXPIRED_VENDOR_RECLAIM"
	GGManager.WindowName[665] = "GUMP_VENDOR_RECLAIM"
	GGManager.WindowName[478] = "ChoiceButtonsStringData"
	GGManager.WindowName[479] = "ChoiceButtonsStringData"
	GGManager.WindowName[9999] = "ChoiceButtonsStringData"
	GGManager.WindowName[10022] = "ChoiceButtonsStringData"
	GGManager.WindowName[684] = "GUMP_CANCEL_VENDOR"
	GGManager.WindowName[2535] = "TwoButtonDialog_Short"
	GGManager.WindowName[9007] = "TwoButtonDialog_Short"
	GGManager.WindowName[2536] = "TwoButtonDialog_Short"
	GGManager.WindowName[502] = "TwoButtonDialog"
	
	-- Virtue Gumps
	GGManager.WindowName[10005] = "GUMP_VIRTUE_MENU"
	GGManager.WindowName[10010] = "GUMP_VIRTUE_INFO"
	GGManager.WindowName[10011] = "GUMP_VIRTUE_INFO"
	GGManager.WindowName[10008] = "GUMP_VIRTUE_INFO"
	GGManager.WindowName[10012] = "GUMP_VIRTUE_INFO"
	GGManager.WindowName[10013] = "GUMP_VIRTUE_INFO"
	GGManager.WindowName[10009] = "GUMP_VIRTUE_INFO"
	GGManager.WindowName[10007] = "GUMP_VIRTUE_INFO"
	GGManager.WindowName[10006] = "GUMP_VIRTUE_INFO"
	
	-- Puzzle Box Gumps
	GGManager.WindowName[298] = "GUMP_PUZZLEBOX"
	GGManager.WindowName[300] = "GUMP_PUZZLEGUESS" 
	GGManager.WindowName[11026]	= "GUMP_LORE_CONVERSATION"
	GGManager.WindowName[999003] = "GUMP_CHOOSE_HAIR"
	GGManager.WindowName[999004] = "GUMP_CHOOSE_HAIR"
	GGManager.WindowName[999037] = "GUMP_DYES"
	GGManager.WindowName[999038] = "GUMP_DYES"
	GGManager.WindowName[999039] = "GUMP_DYES"
	GGManager.WindowName[999040] = "GUMP_DYES"
	GGManager.WindowName[999041] = "GUMP_DYES"
	GGManager.WindowName[999042] = "GUMP_DYES"
	GGManager.WindowName[999043] = "GUMP_HAIRSTYLIST_EIGHT" 
	GGManager.WindowName[667] = "GUMP_GIFT_AOS_LAUNCH"
	GGManager.WindowName[309] = "GUMP_BANNER_DEED"
	GGManager.WindowName[310] = "GUMP_BANNERCHOICE"
	GGManager.WindowName[311] = "GUMP_BANNER_DEED_ADDON"
	
	GGManager.WindowName[9071] = "GUMP_BANNER_DEED"
	GGManager.WindowName[9072] = "GUMP_BANNER_DEED"
	
	GGManager.WindowName[999046] = "GUMP_EDIT_BALLOTBOX"
	GGManager.WindowName[9035] = "GUMP_VACLOAK_GAME1"

	GGManager.WindowName[999016] = "TwoButtonDialog_Short"
	GGManager.WindowName[2546] = "TwoButtonDialog_Short"
	GGManager.WindowName[670] =  "GUMP_BULK_ORDER_PURCHASE"

	GGManager.WindowName[2222] = "TwoButtonDialog"
	GGManager.WindowName[308] = "TwoButtonDialog_Short"
		
	GGManager.WindowName[9024] = "ChoiceButtons"
	GGManager.WindowName[9015] = "TwoButtonDialog_Short"
	GGManager.WindowName[9058] = "TwoButtonDialog_Short"
	GGManager.WindowName[9005] = "TwoButtonDialog_Short"
	GGManager.WindowName[9069] = "TwoButtonDialog_Short"
	GGManager.WindowName[9073] = "TwoButtonDialog_Short"
	GGManager.WindowName[302] = "TwoButtonDialog_Short"
	
	-- FACTION GUMPS
	GGManager.WindowName[9001] = "TwoButtonDialog_Short"
	GGManager.WindowName[9002] = "TwoButtonDialog_Short"
	GGManager.WindowName[15000]		= "GUMP_GOODEVIL"
	GGManager.WindowName[15001]		= "GUMP_GOODEVIL"
	
	GGManager.WindowName[671] = "GUMP_MESSAGE_DETAILS"
	GGManager.WindowName[200] = "OneButtonDialog"
	GGManager.WindowName[601] = "TwoButtonDialog_Short"
	GGManager.WindowName[2223] = "TwoButtonDialog"
	GGManager.WindowName[9022] = "GUMP_SELECT_TARGETING_MODE"
	GGManager.WindowName[659] = "GUMP_SHRINE_TITHE"
	GGManager.WindowName[462] = "GUMP_STABLED_PETS"
	GGManager.WindowName[500] = "GUMP_TITLE"
	GGManager.WindowName[9021] = "GUMP_SELECT_PETITION_TARGET"
	
	GGManager.WindowName[123456] = "TwoButtonDialog_Short"
	GGManager.WindowName[123457] = "TwoButtonDialog_Short"
	GGManager.WindowName[123458] = "ChoiceButtons"

	GGManager.WindowName[9014] = "GUMP_CHOOSE_FORM"

	GGManager.WindowName[678] = "TwoButtonDialog"
	GGManager.WindowName[680] = "TwoButtonDialog"
	
	GGManager.WindowName[999015] = "TwoButtonDialog_Short"
	GGManager.WindowName[999050] = "TwoButtonDialog_Short"
	
	GGManager.WindowName[475] = "AnimalLore"
	GGManager.WindowName[661] = "HouseSecuritySetting"
	GGManager.WindowName[15010] = "GUMP_SOULSTONE"
	
	GGManager.WindowName[600] = "GUMP_MOONGATE"
	GGManager.WindowName[15002] = "GUMP_MURDER_REPORT"
	GGManager.WindowName[658] = "GUMP_NE_FAMILIAR"
	GGManager.WindowName[477] = "GUMP_PET_RESURRECTION"
	GGManager.WindowName[603] = "TwoButtonDialog_Short"
	GGManager.WindowName[662] = "TwoButtonDialog_Short"
	
	GGManager.WindowName[401] = "GUMP_SPECIAL_DYES"
	GGManager.WindowName[402] = "GUMP_LEATHER_DYES"
	GGManager.WindowName[999022] = "GUMP_DYES"
	GGManager.WindowName[999024] = "GUMP_DYES"
	GGManager.WindowName[999025] = "GUMP_DYES"
	
	GGManager.WindowName[9026] = "Monorail"

	GGManager.WindowName[89] = "RUNEBOOK_GUMP"

	GGManager.WindowName[460] = "CraftingWindow"
	GGManager.WindowName[685] = "CraftingWindow"
	
	GGManager.WindowName[403] = "TwoButtonDialog"
	GGManager.WindowName[9047] = "TwoButtonDialog"
	GGManager.WindowName[9064] = "TwoButtonDialog_Short"
	GGManager.WindowName[9025] = "GUMP_CHOICE_TEXT"
	GGManager.WindowName[12350000] = "ChoiceList"
	GGManager.WindowName[9054] = "OneButtonDialog"
	GGManager.WindowName[807] = "GUMP_QUEST_HISTORY"
	GGManager.WindowName[999028] = "GUMP_NEWBIE_TICKETS"
	GGManager.WindowName[999021] = "TwoButtonDialog_Short"

	GGManager.WindowName[42882] = "ChoiceList"
	GGManager.WindowName[71] = "OneButtonDialog"
	GGManager.WindowName[304] = "GUMP_SR_RATING"
	
	GGManager.WindowName[295] = "GUMP_NEWBIE_SCAM"
	GGManager.WindowName[9028] = "GUMP_SIEGE_BLESS"
	GGManager.WindowName[9027] = "GUMP_SIEGE_UNBLESS"
	GGManager.WindowName[23452] = "TwoButtonDialog_Wide"
	
	-- HELP MENU Gumps
	GGManager.WindowName[666] = "GUMP_HELP_MENU" 
	GGManager.WindowName[672] = "TextEntry"
	GGManager.WindowName[296] = "ChoiceList"
	GGManager.WindowName[9019] = "GUMP_TARGET_PETITION_TARGET"
	GGManager.WindowName[9020] = "GUMP_TYPE_PETITION_TARGET"
	GGManager.WindowName[9021] = "GUMP_SELECT_PETITION_TARGET"
	
	-- Quest Gumps
	GGManager.WindowName[800] = "GUMP_QUEST_OFFER"
	GGManager.WindowName[801] = "ChoiceButtons"
	GGManager.WindowName[803] = "OneButtonDialog"
	GGManager.WindowName[805] = "GUMP_QUEST_JOURNAL" 
	GGManager.WindowName[806] = "OneButtonDialog"
	GGManager.WindowName[808] = "OneButtonDialog"
	GGManager.WindowName[809] = "GUMP_QUEST_JOURNAL_DETAILS"
	GGManager.WindowName[810] = "TwoButtonDialog"
	
	-- Lore Quest Gumps
	GGManager.WindowName[11022] =  "GUMP_LORE_QUEST_LOG"
	GGManager.WindowName[11023] =  "ChoiceButtons"
	GGManager.WindowName[11024] = "OneButton"
	GGManager.WindowName[11025] = "OneButtonDialog"
	GGManager.WindowName[11027] = "GUMP_LORE_QUIT_OFFER"
	GGManager.WindowName[11029] = "TwoButtonDialog"

	-- Guild Gumps
	GGManager.WindowName[725] = "GUMP_GUILD_CREATE"
	GGManager.WindowName[726] = "TwoButtonDialog"
	GGManager.WindowName[727] = "GUMP_GUILD_PLR_ROSTER"
	GGManager.WindowName[728] = "GUMP_GUILD_PLR_DETAIL"
	GGManager.WindowName[729] = "GUMP_GUILD_DIPLOMACY"
	GGManager.WindowName[730] = "GUMP_GUILD_RELATIONSHIP"
	GGManager.WindowName[731] = "GUMP_GUILD_WAR"
	GGManager.WindowName[733] = "GUMP_GUILD_MY_INFO"
	GGManager.WindowName[734] = "GUMP_GUILD_ADVSEARCH"
	GGManager.WindowName[999036] = "GUMP_GUILD_DIPLOMACY"

	GGManager.WindowPositionGroup[725] = "Guild"
	GGManager.WindowPositionGroup[726] = "Guild"
	GGManager.WindowPositionGroup[727] = "Guild"
	GGManager.WindowPositionGroup[728] = "Guild"
	GGManager.WindowPositionGroup[729] = "Guild"
	GGManager.WindowPositionGroup[730] = "Guild"
	GGManager.WindowPositionGroup[731] = "Guild"
	GGManager.WindowPositionGroup[733] = "Guild"
	GGManager.WindowPositionGroup[734] = "Guild"
	GGManager.WindowPositionGroup[999036] = "Guild"

	-- house placement gumps	
	GGManager.WindowName[492] = "TwoButtonDialog"
	GGManager.WindowName[503] = "GUMP_HOUSE_COMMIT"
	GGManager.WindowName[507] = "HousePlacementWindow"
	GGManager.WindowName[508] = "HousePlacementWarningWindow" 

	-- VACLOAK Quest
	GGManager.WindowName[9031] = "GUMP_VACLOAK_QUEST"	
	GGManager.WindowName[9032] = "GUMP_VACLOAK_QUEST"
	GGManager.WindowName[9033] = "GUMP_VACLOAK_QUEST"	
	GGManager.WindowName[9034] = "GUMP_VACLOAK_QUEST"   
	GGManager.WindowName[9036] = "GUMP_VACLOAK_QUEST"	
	GGManager.WindowName[9037] = "GUMP_VACLOAK_QUEST"   		
	
	-- house sign gumps
	GGManager.WindowName[2533] = "HouseSignWindow" 
	GGManager.WindowName[687] = "GUMP_HOUSESIGN_VENDOR_LIST"
	GGManager.WindowName[42882] = "ChoiceList"
	GGManager.WindowName[652] = "GUMP_FLIPFLOP"
	GGManager.WindowName[2547] = "HouseSignPlaqueWindow"
	
	-- Two button warning dialogs 
	GGManager.WindowName[2538] = "TwoButtonDialog"
	GGManager.WindowName[486] = "TwoButtonDialog"
	GGManager.WindowName[9009] = "TwoButtonDialog"
	GGManager.WindowName[676] = "TwoButtonDialog"
	GGManager.WindowName[495] = "TwoButtonDialog"
	GGManager.WindowName[496] = "TwoButtonDialog"
	GGManager.WindowName[2534] = "TwoButtonDialog"
	GGManager.WindowName[487] = "TwoButtonDialog"
	GGManager.WindowName[999006] = "TwoButtonDialog"

	GGManager.WindowName[999001] = "GUMP_RECRUIT"
	GGManager.WindowName[69] =  "SIEGE_WARNING"
	GGManager.WindowName[9055] = "TwoButtonDialog_Short"
	GGManager.WindowName[9056] = "TwoButtonDialog_Short"
	GGManager.WindowName[9053] = "GUMP_SELF_RECHARGE_CANNON"
	GGManager.WindowName[506] = "GUMP_UNIQUE_HAIR_DYE"
	GGManager.WindowName[307] = "GUMP_HEAD_REDEED"
	GGManager.WindowName[9049] = "TwoButtonDialog_Short"
	GGManager.WindowName[9050] = "TwoButtonDialog_Short"
	GGManager.WindowName[9023] = "TwoButtonDialog"
	GGManager.WindowName[9043] = "TwoButtonDialog_Short"
	GGManager.WindowName[999026] = "GUMP_REALLY_IMPRISON_TARGET"
	
	-- One button notice dialogs 
	GGManager.WindowName[501] = "OneButtonDialog"
	GGManager.WindowName[504] = "OneButtonDialog"
	GGManager.WindowName[493] = "OneButtonDialog"
	GGManager.WindowName[244] = "OneButtonDialog"
	GGManager.WindowName[494] = "OneButtonDialog"
	GGManager.WindowName[663] = "OneButtonDialog"
	GGManager.WindowName[130] = "OneButtonDialog"
	GGManager.WindowName[99999] = "OneButtonDialog"
	GGManager.WindowName[999027] = "OneButtonDialog"
	GGManager.WindowName[999035] = "GUMP_TROPHYCHOICE"

	GGManager.WindowName[999019] = "GUMP_NAVAL_TREASURE_MESSAGE"
	GGManager.WindowName[999017] = "GUMP_HOLIDAY_GUMP"
	
	GGManager.WindowName[999007] = "TwoButtonDialog_Short"
	GGManager.WindowName[999008] = "GUMP_AGREED_TO_PURCHASE_CONFIRM"
	GGManager.WindowName[999010] = "OneButtonDialog"
	GGManager.WindowName[9048] = "GUMP_HERALD"
	
	GGManager.WindowName[9006] = "GUMP_POWERSCROLL"
	GGManager.WindowName[673] = "GUMP_PROMO_7TH_TAPESTRY"
	GGManager.WindowName[9010] = "GUMP_PROMO_CODE"
	GGManager.WindowName[12350001] = "GUMP_TRACKING_TWO"
	GGManager.WindowName[674] = "GUMP_PROMO_7TH_CHOICE"
	GGManager.WindowName[669] = "GUMP_BULK_ORDER_FILTER"
	GGManager.WindowName[668] = "BULK_ORDER_BOOK"
	GGManager.WindowName[10002] = "GUMP_BARKEEP_TITLE"
	GGManager.WindowName[999012] = "GUMP_FLIPFLOP"
	GGManager.WindowName[5009] = "GUMP_VENDORBARBIE"
	GGManager.WindowName[999014] = "GUMP_VENDORBARBIE_SILVER"
	GGManager.WindowName[16000] = "GUMP_ENGRAVING_TOOL_NAME_ENTRY"
	GGManager.WindowName[455] = "GUMP_DE_PLAYER_BULKOFFER"
	GGManager.WindowName[456] = "GUMP_DE_ITEM_BULKDEED"

	GGManager.WindowName[10001] = "GUMP_BARKEEP_MENU"
	GGManager.WindowName[9044] = "GUMP_LUCKY_DEALER"
	GGManager.WindowName[677] = "GUMP_PROMO_NAMECHANGE"
	GGManager.WindowName[201] =  "OneButton"
		
	GGManager.WindowName[999047] = "GUMP_VOLUNTEER_MEMORIAL"
	
	GGManager.WindowName[999011] = "GUMP_NEW_PLAYER_INSTRUCTION"
	GGManager.WindowName[999044] = "TwoButtonDialog_Short"
	GGManager.WindowName[999045] = "TwoButtonDialog_Short"
	
	GGManager.WindowName[9063] = "GUMP_MADMAGE_ANDREWS_CARD"
	
	-- 10th Anniversary Map
	GGManager.WindowName[999051] = "GUMP_PROMO_10TH_MAP"
	-- body sculptor npc
	GGManager.WindowName[688] = "FaceSelectionWindow"
	GGManager.WindowName[689] = "GUMP_BODY_SCULPTOR_MAIN_SELECTION"
	GGManager.WindowName[999043] = "GUMP_HAIRSTYLIST_EIGHT"
	-- text entry
	GGManager.WindowName[686] = "SingleLineTextEntry"
	
	GGManager.WindowName[9068] = "TwoButtonDialog"
	
	-- Cupid - Throbbing Heart menu
	GGManager.WindowName[999054] = "GUMP_CUPID_MENU"
	GGManager.WindowName[999055] = "TwoButtonDialog"

	-- Gumps to not display in KR
	GGManager.WindowName[10014] = "DO_NOT_DISPLAY"
	GGManager.WindowName[464] = "DO_NOT_DISPLAY"
end

function GGManager.getAllKnownWindows()
	return GGManager.knownWindows
end

function GGManager.getAllWindowsForID( gumpID, objectID )
	local filteredWindows = {}
	
	for name, gumpData in pairs(GGManager.knownWindows) do
		if gumpID == gumpData.gumpID then
			if objectID == nil or objectID == gumpData.objectID then
				table.insert( filteredWindows, gumpData )
			end
		end
	end
	
	return filteredWindows 
end

function GGManager.registerWindow( windowName, windowData )
	GGManager.knownWindows[windowName] = windowData
end

function GGManager.unregisterWindow( windowName )
	GGManager.knownWindows[windowName] = nil
end

function GGManager.unregisterActiveWindow()
	local windowName = WindowUtils.GetActiveDialog()
	GGManager.knownWindows[windowName] = nil
end

function GGManager.destroyWindow( windowName, shouldUnregister )
	if windowName ~= nil and DoesWindowNameExist(windowName) == true then	
		local windowData = GGManager.knownWindows[windowName]
		if windowData ~= nil and windowData.gumpID ~= nil then
			local savePositionGroup = GGManager.WindowPositionGroup[windowData.gumpID] or GGManager.WindowName[windowData.gumpID]
			WindowUtils.SaveWindowPosition(windowName, false, savePositionGroup)
		end
		
		DestroyWindow( windowName )
	end

	if windowName ~= nil and (shouldUnregister == nil or shouldUnregister == GGManager.DELETE_DATA) then
		GGManager.unregisterWindow( windowName )
	end
end

function GGManager.destroyActiveWindow( shouldUnregister )
	local windowName = WindowUtils.GetActiveDialog()
	GGManager.destroyWindow( windowName, shouldUnregister )
end

function GGManager.GGClose()
	local gumpID = WindowData.CloseGG.RetId
	local foundWindows = GGManager.getAllWindowsForID( gumpID )
	for windowIndex, windowData in pairs(foundWindows) do
		GGManager.destroyWindow( windowData.windowName )
	end
end

function GGManager.registerOnCreateCallback( windowName, fn )
	GGManager.onCreateCallback[windowName] = fn
end

function GGManager.unregisterOnCreateCallback( windowName )
	GGManager.onCreateCallback[windowName] = nil
end

function GGManager.GGArrived()
	local gumpId = WindowData.GG_Core.GumpId
	local windowName = GGManager.WindowName[gumpId]

	if windowName and GGManager.onCreateCallback[windowName] then
		if UO_GenericGump and UO_GenericGump.debug then
			UO_GenericGump.debug( StringToWString("calling "..windowName.."'s onCreateCallback function ") )
		end
		if GGManager.onCreateCallback[windowName]() == GGManager.NEW_GUMP_HAS_BEEN_HANDLED then	
			if UO_GenericGump and UO_GenericGump.debug then
				UO_GenericGump.debug( StringToWString(windowName)..L" has been handled by the callback. Exiting GGManager.GGArrived") 
			end
			return
		end
	end

	if windowName and windowName == "DO_NOT_DISPLAY" then
		return false
	end

	if not windowName then
		return false
	end
		
	if windowName == "KnownBrokenGump" then
		return false
	end
	
	GGManager.NumOfGumps = GGManager.NumOfGumps + 1	
	local gumpName = GGManager.GumpName[gumpId] or  windowName.."-"..GGManager.NumOfGumps

	CreateWindowFromTemplate( gumpName, windowName, "Root" )

	local savePositionGroup = GGManager.WindowPositionGroup[gumpId] or windowName
	WindowUtils.RestoreWindowPosition(gumpName, false, savePositionGroup)

	if UO_GenericGump and UO_GenericGump.debug then
		UO_GenericGump.debug( StringToWString("Created new window "..gumpName.." using template "..windowName) )
	end
end

function GGManager.ConcatStringFromTID(TIDTable, spacer, beginIdx, endIdx)
	result = L""
	for i, tid in ipairs(TIDTable) do
		if i>endIdx then break end
		
		if i>=beginIdx then
			result = result..GetStringFromTid(tonumber(tid))..spacer
		end
	end
	return result
end

function GGManager.stripMarkup(str, replaceEmptyString)
	if replaceEmptyString == true and (str == L"" or str == "") then
		str = L" "
	end
	str = WindowUtils.translateMarkup(str)
	if replaceEmptyString == true and (str == L"" or str == "") then
		str = L" "
	end
	return str
end

function GGManager.translateTID(tid)
	if not tid or tonumber(tid) == nil then
		return L""
	end
	result = GetStringFromTid( tonumber(tid) ) 
	if not result then
		return L""
	end
	
	return WindowUtils.translateMarkup(result)
end

function GGManager.BetaTesterHelpMessage()
	return L""
end

function GGManager.tableToString( data, spacing )
	spacing = spacing or L"  "
	
	local str = L"table: "
	if data.name and type(data.name) == "wstring" then
		str = str..data.name
	end
	str = str..L"\n"

	for k, v in pairs( data ) do
		local keyName = GGManager.convertToWString( k ) or L"<"..StringToWString( type(k) )..L">"	
		local valueName
		
		if type( v ) == "table" then
			valueName = GGManager.tableToString( v, L"  "..spacing  )
		else
			valueName = GGManager.convertToWString( v ) or L"<"..StringToWString( type(v) )..L">"
		end
		
		str = str..spacing..keyName..L" = "..valueName..L"\n"
	end
	
	return str
end

function GGManager.convertToWString( value )
	local valueName 
	
	if type( value ) == "wstring" then
		valueName = value
	elseif type( value ) == "string" then
		valueName = StringToWString( value )
	elseif type( value ) == "boolean" or type( value ) == "number" then
		valueName = StringToWString( tostring(value) )
	end
	
	return valueName
end

function GGManager.printTable( data, name )
	if UO_GenericGump and UO_GenericGump.debug then
		UO_GenericGump.debug( GGManager.tableToString( data, name ) )
	end
end

function GGManager.GGParseData()
	GumpsParsing.CheckGumpType(0)
end
