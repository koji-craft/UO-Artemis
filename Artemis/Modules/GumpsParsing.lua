----------------------------------------------------------------
-- Artemis Priority Override: GumpsParsing
-- File: Modules/GumpsParsing.lua
--
-- Overrides Source/GumpsParsing.lua (kept untouched per Rule 6)
-- with UTF-8 GenericGump label recovery, refreshed window ID
-- re-binding, and safe fallbacks when optional Default UI
-- windows (such as CrystalPortal) are not yet loaded.
----------------------------------------------------------------

GumpsParsing = GumpsParsing or {}

----------------------------------------------------------------
-- Local Variables
----------------------------------------------------------------

GumpsParsing.ParsedGumps = GumpsParsing.ParsedGumps or {} -- contains the name of all the identified gumps

GumpsParsing.ToShow = GumpsParsing.ToShow or {}
-- BUG-594: Unknown 1Hz auto-refreshing gumps (e.g. VvV battle status gump) are marked passthrough
-- so Artemis never mutates, hides, or runs multi-module label scans against them (matches Default UI 1:1).
GumpsParsing.PassthroughGumpIds = GumpsParsing.PassthroughGumpIds or {}
GumpsParsing._RecentGumpLifecycle = GumpsParsing._RecentGumpLifecycle or {}
-- BUG-609: Dynamically discovered managed custom-ID gumps (e.g. EA non-498 Runic Atlas) are
-- permanently shielded from PassthroughGumpIds false positives.
GumpsParsing.KnownManagedGumpIds = GumpsParsing.KnownManagedGumpIds or {}

GumpsParsing.SOSTids = {1153537, 1153538, 1153539, 1153540, 1153541, 1153542, 1153543, 1153544, 1153545, 1153546, 1153547, 1153548, 1153549, 1153550, 1153584, 1153585, 1153586}


GumpsParsing.GumpMaps = {
--		ID			NAME							  SHOW?
	[999002] = 	{name="TCGump",						show=1};
	[10014]  = 	{name="Virtues",					show=1};
	[805]    = 	{name="QuestLog",					show=1};
	-- GUILD
	[725]    = 	{name="GuildMenuCreate",			show=1};
	[726]    = 	{name="GuildInvite",				show=1};
	[727]    = 	{name="GuildMenuRoster",			show=1};
	[728]    = 	{name="GuildMenuPlayerDetails", 	show=1};
	[729]    = 	{name="GuildMenuDiplomacy",			show=1};
	[730]    = 	{name="GuildMenuRelationship",		show=1};
	[731]    = 	{name="GuildMenuWar",				show=1};
	[733]    = 	{name="GuildMenuMyGuild",			show=1};
	[734]    = 	{name="GuildMenuAdvSearch",			show=1};

	-- HELP
	[666]    = 	{name="HelpMenu",					show=1};
	[672]    = 	{name="HelpMenu",					show=1}; -- "GUMP_PAGE_TEXTENTRY"
	[296]    = 	{name="HelpMenu",					show=1}; -- "GUMP_STUCK_PLAYER"
	[9019]   = 	{name="HelpMenu",					show=1}; -- "GUMP_TARGET_PETITION_TARGET"
	[9020]   = 	{name="HelpMenu",					show=1}; -- "GUMP_TYPE_PETITION_TARGET"
	[9021]   = 	{name="HelpMenu",					show=1}; -- "GUMP_SELECT_PETITION_TARGET"

	[999019] =	{name="SOS",						show=0};
	[999060] =	{name="LoyaltyRating",				show=1};

	[460]    =	{name="CraftingMenu",				show=1};
	[685]    =	{name="CraftingMenu",				show=1};

	[464]    =	{name="HousePlacementMenu",			show=1};
	[452]    =	{name="VeteranRewardMain",			show=1};
	[453]    =	{name="VeteranRewardCategories",	show=1};
	[9083]   =	{name="HTML_Book",					show=0};
	[999074] =	{name="TitlesMenu",					show=1};
	[999071] =	{name="InsuranceMenu",				show=1};
	[9178]   =	{name="CityStone",					show=1};
	[17000]  =	{name="CleanupBritannia",			show=1};
	[800]    =	{name="QuestOffer",					show=1};
	[806]    =	{name="QuestConversation",			show=1};
	[475]    =	{name="AnimalLore",					show=1};
	[600]    =	{name="Moongate",					show=1};
	[9008]   =	{name="BulletinBoard",				show=1};
	[999059] =	{name="ImbuingMenu",				show=1};
	[455]    =	{name="BODOffer",					show=1};
	[456]    =	{name="BOD",						show=1};
	[403]    =	{name="SixMonthsReward",			show=0};

	-- VENDOR SEARCH
	[999112] =	{name="VendorSearch",				show=1};
	[999113] =	{name="VendorSearchResults",		show=1};
	[999115] =	{name="VendorSearchSearching",		show=1};

	-- PLANTS
	[29842]  =	{name="Plant",						show=1};
	[29582]  =	{name="PlantEmptyBowl",				show=1};
	[22222]  =	{name="PlantReproduction",			show=1};

	[100001] =	{name="TransferCrateWarning",		show=1};
	[999057] =	{name="EnchantSpell",				show=1};
	[9014]   =	{name="IconsGump",					show=1};
	[658]    =	{name="SummonFamiliarMenu",			show=1};

	[999013] =	{name="CharacterCopyMain",			show=1};
	[200001] =	{name="CharacterCopyShardSelect",	show=1};
	[300001] =	{name="TransferCheckPacking",		show=1};
	[498]    =	{name="RunicAtlas",					show=0};
}


----------------------------------------------------------------
-- GumpsParsing Functions
----------------------------------------------------------------

function GumpsParsing.MarkManagedGump(gumpID, kind)
	local numId = tonumber(gumpID)
	if not numId or numId == 0 then
		return
	end
	GumpsParsing.KnownManagedGumpIds[numId] = kind or "Managed"
	if GumpsParsing.PassthroughGumpIds then
		GumpsParsing.PassthroughGumpIds[numId] = nil
	end
	if GumpsParsing._RecentGumpLifecycle then
		GumpsParsing._RecentGumpLifecycle[numId] = nil
	end
end

local function CountGumpButtons(gumpID, windowName)
	local btnCount = 0
	if windowName and windowName ~= "" and GenericGump and GenericGump.ButtonsByWindow and type(GenericGump.ButtonsByWindow[windowName]) == "table" then
		btnCount = #GenericGump.ButtonsByWindow[windowName]
	end
	if btnCount == 0 and GumpData and GumpData.Gumps and GumpData.Gumps[gumpID] and type(GumpData.Gumps[gumpID].Buttons) == "table" then
		for _ in pairs(GumpData.Gumps[gumpID].Buttons) do
			btnCount = btnCount + 1
		end
	end
	return btnCount
end

function GumpsParsing.NoteGumpLifecycle(gumpID, windowName, kind)
	if not gumpID then
		return
	end
	if (GumpsParsing.GumpMaps and GumpsParsing.GumpMaps[gumpID])
		or (GumpsParsing.KnownManagedGumpIds and GumpsParsing.KnownManagedGumpIds[gumpID])
	then
		return
	end
	if kind == "arrive" and windowName and windowName ~= ""
		and Artemis and Artemis.RunebookManager and Artemis.RunebookManager.IsRunicAtlasWindow
	then
		local gData = GumpData and GumpData.Gumps and GumpData.Gumps[gumpID]
		local okA, isAtlas = pcall(Artemis.RunebookManager.IsRunicAtlasWindow, windowName, gumpID, gData)
		if okA and isAtlas == true then
			GumpsParsing.MarkManagedGump(gumpID, "RunicAtlas")
			return
		end
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local rec = GumpsParsing._RecentGumpLifecycle[gumpID]
	if not rec then
		GumpsParsing._RecentGumpLifecycle[gumpID] = { lastWin = windowName or "", lastAt = now, rapidCount = 0 }
		return
	end
	if kind == "arrive" and windowName and windowName ~= "" and windowName ~= rec.lastWin then
		-- BUG-609: Never auto-passthrough interactive gumps (>2 buttons such as Runic Atlas / Jewelry Box / Davies' Locker).
		-- Only pure display-only 1Hz server HUD gumps (btnCount <= 2) with 3+ consecutive unclicked 0.4s..2.5s refreshes qualify.
		local btnCount = CountGumpButtons(gumpID, windowName)
		local lastClick = (GenericGump and tonumber(GenericGump._LastClickAt)) or -999
		local isUserDriven = ((now - lastClick) <= 2.0)
		local dt = now - (rec.lastAt or 0)
		if btnCount <= 2 and (not isUserDriven) and dt >= 0.4 and dt <= 2.5 then
			rec.rapidCount = (rec.rapidCount or 0) + 1
			if rec.rapidCount >= 3 then
				GumpsParsing.PassthroughGumpIds[gumpID] = true
				if GenericGump and GenericGump.ProbeLog then
					GenericGump.ProbeLog("PASSTHROUGH_1HZ", gumpID, windowName, "rapidCount=" .. tostring(rec.rapidCount))
				end
			end
		else
			rec.rapidCount = 0
		end
		rec.lastWin = windowName
		rec.lastAt  = now
	elseif kind == "shutdown" then
		rec.lastShutdownAt = now
	end
end

local function HasVvVSignatureInGumpData(data)
	if type(data) ~= "table" or type(data.Labels) ~= "table" then
		return false
	end
	for _, lbl in pairs(data.Labels) do
		if type(lbl) == "table" then
			local rawW = nil
			if type(lbl.text) == "wstring" and lbl.text ~= L"" then
				rawW = lbl.text
			elseif lbl.tid and tonumber(lbl.tid) and tonumber(lbl.tid) > 0 and GetStringFromTid then
				local okT, tw = pcall(GetStringFromTid, tonumber(lbl.tid))
				if okT and type(tw) == "wstring" and tw ~= L"" then
					rawW = tw
				end
			end
			if rawW then
				local s = (Artemis and Artemis.S and Artemis.S(rawW)) or (WStringToString and WStringToString(rawW)) or ""
				if s ~= "" then
					local low = string.lower(s)
					if string.find(low, "fight for the altar", 1, true)
						or string.find(low, "vice vs virtue", 1, true)
						or string.find(low, "vice versus virtue", 1, true)
						or string.find(low, "occupying guild", 1, true)
						or string.find(s, "祭壇", 1, true)
						or string.find(s, "占領ギルド", 1, true)
					then
						return true
					end
				end
			end
		end
	end
	return false
end

function GumpsParsing.IsPassthroughGump(gumpID, data)
	if not gumpID then return false end
	if (GumpsParsing.GumpMaps and GumpsParsing.GumpMaps[gumpID])
		or (GumpsParsing.KnownManagedGumpIds and GumpsParsing.KnownManagedGumpIds[gumpID])
	then
		return false
	end
	if GumpsParsing.PassthroughGumpIds and GumpsParsing.PassthroughGumpIds[gumpID] then
		return true
	end
	if data and HasVvVSignatureInGumpData(data) then
		GumpsParsing.PassthroughGumpIds[gumpID] = true
		if GenericGump and GenericGump.ProbeLog then
			GenericGump.ProbeLog("PASSTHROUGH_VVV", gumpID, data.windowName or "", "sig=vvv")
		end
		return true
	end
	return false
end

function GumpsParsing.CheckGumpType(timePassed)
	if GenericGump and GenericGump.ProbeLog then
		GenericGump.ProbeLog("CHECK_GUMP_PRE", 0, "", "")
	end
	if GenericGump and GenericGump.PendingRefreshedGumps and GumpData and GumpData.Gumps then
		for gId, savedData in pairs(GenericGump.PendingRefreshedGumps) do
			if savedData and savedData.windowName and DoesWindowNameExist(savedData.windowName) then
				if not GumpData.Gumps[gId] then
					GumpData.Gumps[gId] = savedData
				end
			end
			GenericGump.PendingRefreshedGumps[gId] = nil
		end
	end
	if GenericGump and GenericGump.HasPendingLabels and GenericGump.FixGarbledLabels then
		pcall(GenericGump.FixGarbledLabels)
	end
	if not GumpData then
		return
	end

	local ok, err = pcall(GumpsParsing.MainParsingCheck, timePassed)
	if not ok and Interface and Interface.ErrorTracker then
		Interface.ErrorTracker(ok, err)
	end

	ok, err = pcall(GumpsParsing.ShowHide, timePassed)
	if not ok and Interface and Interface.ErrorTracker then
		Interface.ErrorTracker(ok, err)
	end

	if PaperdollWindow and PaperdollWindow.IsSilentInsuranceActive and PaperdollWindow.IsSilentInsuranceActive() then
		pcall(PaperdollWindow.ProcessInsuranceQueue)
	end
	if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.OnGumpTick then
		pcall(Artemis.VeteranReward.OnGumpTick)
	end
	if GenericGump then
		GenericGump.IsDirty = (GenericGump.HasPendingLabels == true)
			or (GenericGump.PendingRefreshedGumps ~= nil and next(GenericGump.PendingRefreshedGumps) ~= nil)
	end
end

-- assign the parent window name and adds the text labels to the structure
function GumpsParsing.MainParsingCheck(timePassed)
	if not GumpData or not GumpData.Gumps then
		return
	end

	for gumpID, data in pairs(GumpData.Gumps) do
		if not gumpID then
			continue
		end

		local childWin = (type(data) == "table") and (
			(data.Labels and data.Labels[1] and data.Labels[1].windowName)
			or (data.Images and data.Images[1] and data.Images[1].windowName)
			or (data.Buttons and data.Buttons[1])
		) or nil
		if childWin and childWin ~= "" and DoesWindowNameExist(childWin) and WindowUtils and WindowUtils.GetTopmostDialog then
			childWin = WindowUtils.GetTopmostDialog(childWin) or childWin
		end

		local forceInsuranceReparse = (
			PaperdollWindow
			and PaperdollWindow.IsSilentInsuranceActive
			and PaperdollWindow.IsSilentInsuranceActive()
			and (
				gumpID == 999071
				or (PaperdollWindow.IsInsuranceConfirmGump and PaperdollWindow.IsInsuranceConfirmGump(gumpID, data))
			)
		)

		if GumpsParsing.ParsedGumps[gumpID] and not forceInsuranceReparse then
			local curWin = GumpData.Gumps[gumpID] and GumpData.Gumps[gumpID].windowName
			if curWin and curWin ~= "" and DoesWindowNameExist(curWin) and (not childWin or childWin == curWin) then
				continue
			end
			GumpsParsing.ParsedGumps[gumpID] = nil
		end

		if not GumpData.Gumps[gumpID].windowName or not DoesWindowNameExist(GumpData.Gumps[gumpID].windowName) or (childWin and childWin ~= GumpData.Gumps[gumpID].windowName and DoesWindowNameExist(childWin)) then
			if childWin and childWin ~= "" and DoesWindowNameExist(childWin) then
				GumpData.Gumps[gumpID].windowName = childWin
				if GenericGump.LastGump == childWin then
					GenericGump.LastGump = ""
				end
			else
				GumpData.Gumps[gumpID].windowName = GenericGump.LastGump or ""
				GenericGump.LastGump = ""
			end
		end

		if GumpData.Gumps[gumpID].windowName and GumpData.Gumps[gumpID].windowName ~= "" then
			GenericGump.GumpsList[GumpData.Gumps[gumpID].windowName] = gumpID
			GumpsParsing.NoteGumpLifecycle(gumpID, GumpData.Gumps[gumpID].windowName, "arrive")
		end

		if GenericGump and GenericGump.ProbeLog then
			GenericGump.ProbeLog("PARSING_ENTER", gumpID, GumpData.Gumps[gumpID].windowName or "", "")
		end

		-- BUG-594: Complete zero-interference passthrough for VvV battle status & rapid 1Hz unknown gumps (Default UI parity)
		if GumpsParsing.IsPassthroughGump(gumpID, GumpData.Gumps[gumpID]) then
			GumpsParsing.ParsedGumps[gumpID] = "PassthroughGump"
			GumpsParsing.ToShow[gumpID] = 1
			continue
		end

		-- BUG-122: Dispatch to MessageConsole BEFORE GumpMaps branch (skips only high-frequency dedicated UI gumps)
		if Artemis and Artemis.MessageConsole and Artemis.MessageConsole.OnOtherGumpArrived
			and not (gumpID == 999112 or gumpID == 999113 or gumpID == 999115
				or gumpID == 498 or gumpID == 475 or gumpID == 452 or gumpID == 453
				or gumpID == 403 or gumpID == 999071 or gumpID == 999060 or gumpID == 999074) then
			if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("MC_PRE", gumpID, GumpData.Gumps[gumpID].windowName or "", "") end
			pcall(Artemis.MessageConsole.OnOtherGumpArrived, gumpID, GumpData.Gumps[gumpID])
			if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("MC_POST", gumpID, GumpData.Gumps[gumpID].windowName or "", "") end
		end

		if GumpsParsing.GumpMaps[gumpID] then
			GumpsParsing.ParsedGumps[gumpID] = GumpsParsing.GumpMaps[gumpID].name
			GumpsParsing.ToShow[gumpID] = GumpsParsing.GumpMaps[gumpID].show
			if GumpsParsing.GumpMaps[gumpID].name == "SOS" then
				if MapCommon then
					GumpsParsing.SOSGump(data)
					GumpsParsing.DestroyGump(gumpID)
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "CraftingMenu" then
				local label1Tid = GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[1] and GumpData.Gumps[gumpID].Labels[1].tid
				if label1Tid == 1044001 then
					GumpsParsing.ParsedGumps[gumpID] = "AlchemyMenu"
				elseif label1Tid == 1044002 then
					GumpsParsing.ParsedGumps[gumpID] = "BlacksmithMenu"
				elseif label1Tid == 1044003 then
					GumpsParsing.ParsedGumps[gumpID] = "CookingMenu"
				elseif label1Tid == 1044004 then
					GumpsParsing.ParsedGumps[gumpID] = "CarpentryMenu"
				elseif label1Tid == 1044005 then
					GumpsParsing.ParsedGumps[gumpID] = "TailoringMenu"
				elseif label1Tid == 1044006 then
					GumpsParsing.ParsedGumps[gumpID] = "BowcraftMenu"
				elseif label1Tid == 1044007 then
					GumpsParsing.ParsedGumps[gumpID] = "TinkeringMenu"
				elseif label1Tid == 1044008 then
					GumpsParsing.ParsedGumps[gumpID] = "CartographyMenu"
				elseif label1Tid == 1044009 then
					GumpsParsing.ParsedGumps[gumpID] = "InscriptionMenu"
				elseif label1Tid == 1044500 then
					GumpsParsing.ParsedGumps[gumpID] = "MasonryMenu"
				elseif label1Tid == 1044622 then
					GumpsParsing.ParsedGumps[gumpID] = "GlassblowingMenu"
				end
			elseif gumpID == 999112 or gumpID == 999113 or gumpID == 999115
				or GumpsParsing.GumpMaps[gumpID].name == "VendorSearch"
				or GumpsParsing.GumpMaps[gumpID].name == "VendorSearchResults"
				or GumpsParsing.GumpMaps[gumpID].name == "VendorSearchSearching" then
				if Artemis and Artemis.VendorSearch and Artemis.VendorSearch.OnGumpArrived then
					local showNative = (Artemis.VendorSearch.State and Artemis.VendorSearch.State.showNativeGump) and 1 or 0
					GumpsParsing.ToShow[gumpID] = showNative
					pcall(Artemis.VendorSearch.OnGumpArrived, gumpID, GumpData.Gumps[gumpID])
				elseif GumpsParsing.GumpMaps[gumpID].name == "VendorSearch" and VendorSearch and VendorSearch.WindowName then
					if not DoesWindowNameExist(VendorSearch.WindowName) then
						CreateWindow(VendorSearch.WindowName, true)
					else
						if VendorSearch.UpdateButtonsMap then VendorSearch.UpdateButtonsMap() end
						if VendorSearch.SetLoading then VendorSearch.SetLoading(false) end
					end
					GumpsParsing.ToShow[gumpID] = 0
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "HTML_Book" then
				local label1Tid = GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[1] and GumpData.Gumps[gumpID].Labels[1].tid
				if label1Tid == 1150074 then
					GumpsParsing.ParsedGumps[gumpID] = "CorruptedCrystalPortal"
					if CrystalPortal and CrystalPortal.Toggle then
						CrystalPortal.Toggle()
						GumpsParsing.DestroyGump(gumpID)
					else
						GumpsParsing.ToShow[gumpID] = 1
					end
				elseif label1Tid == 1113945 then
					GumpsParsing.ParsedGumps[gumpID] = "CrystalPortal"
					if CrystalPortal and CrystalPortal.Toggle then
						CrystalPortal.Toggle()
						GumpsParsing.DestroyGump(gumpID)
					else
						GumpsParsing.ToShow[gumpID] = 1
					end
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif gumpID == 452 or gumpID == 453 or gumpID == 403 or GumpsParsing.GumpMaps[gumpID].name == "SixMonthsReward" then
				if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.OnGumpArrived then
					GumpsParsing.ToShow[gumpID] = 0
					pcall(Artemis.VeteranReward.OnGumpArrived, gumpID, GumpData.Gumps[gumpID])
				elseif GumpsParsing.GumpMaps[gumpID].name == "SixMonthsReward" then
					GumpsParsing.SixMonthsRewardGump()
				end
			elseif gumpID == 475 or GumpsParsing.GumpMaps[gumpID].name == "AnimalLore" then
				local lData = GumpData.Gumps[gumpID]
				local hasLoreLabels = (type(lData) == "table")
					and (
						(type(lData.Labels) == "table" and next(lData.Labels) ~= nil)
						or (lData.windowName and GenericGump and GenericGump.LabelsByWindow and type(GenericGump.LabelsByWindow[lData.windowName]) == "table" and #GenericGump.LabelsByWindow[lData.windowName] > 0)
					)
				if not hasLoreLabels then
					GumpsParsing.ParsedGumps[gumpID] = nil
					GumpsParsing.ToShow[gumpID] = 1
				elseif Artemis and Artemis.AnimalLore and Artemis.AnimalLore.OnLoreGumpArrived then
					GumpsParsing.ToShow[gumpID] = 1
					pcall(Artemis.AnimalLore.OnLoreGumpArrived, gumpID, lData)
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "LoyaltyRating" then
				if PaperdollWindow and PaperdollWindow.OnLoyaltyGumpArrived then
					local ok, hideIt = pcall(PaperdollWindow.OnLoyaltyGumpArrived, gumpID, data)
					if ok and hideIt then
						GumpsParsing.ToShow[gumpID] = 0
					end
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "InsuranceMenu" then
				if PaperdollWindow and PaperdollWindow.OnInsuranceGumpArrived then
					local ok, hideIt = pcall(PaperdollWindow.OnInsuranceGumpArrived, gumpID, data, false)
					if ok and hideIt then
						GumpsParsing.ToShow[gumpID] = 0
					end
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "TransferCrateWarning" then
				Interface.UnpackTransferCrate = true
			elseif GumpsParsing.GumpMaps[gumpID].name == "SummonFamiliarMenu" and Interface.ForceFamiliar and Interface.ForceFamiliar ~= 0 then
				local button = Interface.ForceFamiliar
				if SpellsInfo and SpellsInfo.SumonFamiliarSkillRequirements and SpellsInfo.SumonFamiliarSkillRequirements(button) == 1 then
					button = 0
				end
				if button ~= 0 then
					GumpsParsing.PressButton(gumpID, Interface.ForceFamiliar)
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "EnchantSpell" and Interface.ForceEnchant and Interface.ForceEnchant ~= 0 then
				GumpsParsing.PressButton(gumpID, Interface.ForceEnchant)
				GumpsParsing.ToShow[gumpID] = 0
			elseif GumpsParsing.GumpMaps[gumpID].name == "RunicAtlas" then
				-- [BUG-091] Never set ToShow=1 before off-screen staging; stage at (-5000,-5000) + alpha=0 first
				GumpsParsing.ToShow[gumpID] = 0
				local rawAtlasWin = GumpData.Gumps[gumpID] and GumpData.Gumps[gumpID].windowName
				if rawAtlasWin and rawAtlasWin ~= "" and DoesWindowNameExist(rawAtlasWin) then
					if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.StageRawAtlasOffscreen then
						Artemis.RunebookManager.StageRawAtlasOffscreen(rawAtlasWin)
					else
						WindowSetAlpha(rawAtlasWin, 0.0)
						WindowSetFontAlpha(rawAtlasWin, 0.0)
						WindowClearAnchors(rawAtlasWin)
						WindowAddAnchor(rawAtlasWin, "topleft", "Root", "topleft", -5000, -5000)
						if WindowForceProcessAnchors then pcall(WindowForceProcessAnchors, rawAtlasWin) end
						if not WindowGetShowing(rawAtlasWin) then
							WindowSetShowing(rawAtlasWin, true)
						end
					end
				end
				if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnRunicAtlasUpdated then
					pcall(Artemis.RunebookManager.OnRunicAtlasUpdated, gumpID, GumpData.Gumps[gumpID])
				end
				if rawAtlasWin and rawAtlasWin ~= "" and DoesWindowNameExist(rawAtlasWin) and WindowGetShowing(rawAtlasWin) then
					GumpsParsing.ToShow[gumpID] = 1
				else
					GumpsParsing.ToShow[gumpID] = 0
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "IconsGump" then
				if GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[2] and GumpData.Gumps[gumpID].Labels[2].tid == 1063394 and Interface.ForceAnimal and Interface.ForceAnimal ~= 0 then
					GumpsParsing.ParsedGumps[gumpID] = "AnimalFormMenu"
					local button = SpellsInfo and SpellsInfo.GetButtonID and SpellsInfo.GetButtonID(Interface.ForceAnimal) or 0
					if button ~= 0 then
						GumpsParsing.PressButton(gumpID, button)
						GumpsParsing.ToShow[gumpID] = 0
					else
						GumpsParsing.ToShow[gumpID] = 1
					end
				elseif GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[2] and GumpData.Gumps[gumpID].Labels[2].tid == 1080151 and Interface.ForceSpellTrigger and Interface.ForceSpellTrigger ~= 0 then
					GumpsParsing.ParsedGumps[gumpID] = "SpellTriggerMenu"
					local button = SpellsInfo and SpellsInfo.GetButtonIDST and SpellsInfo.GetButtonIDST(Interface.ForceSpellTrigger) or 0
					if button ~= 0 then
						GumpsParsing.PressButton(gumpID, Interface.ForceSpellTrigger)
						GumpsParsing.ToShow[gumpID] = 0
					else
						GumpsParsing.ToShow[gumpID] = 1
					end
				elseif GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[2] and GumpData.Gumps[gumpID].Labels[2].tid == 1015234 and Interface.ForcePolymorph and Interface.ForcePolymorph ~= 0 then
					GumpsParsing.ParsedGumps[gumpID] = "PolymorphMenu"
					local num = Interface.ForcePolymorph + 1
					if num >= 12 then
						num = num + 2
					end
					GumpsParsing.PressButton(gumpID, num)
					GumpsParsing.ToShow[gumpID] = 0
				end
			end
		elseif PaperdollWindow and PaperdollWindow.IsInsuranceConfirmGump and PaperdollWindow.IsInsuranceConfirmGump(gumpID, data) then
			GumpsParsing.ParsedGumps[gumpID] = "InsuranceConfirmMenu"
			GumpsParsing.ToShow[gumpID] = 1
			if PaperdollWindow.OnInsuranceGumpArrived then
				local ok, hideIt = pcall(PaperdollWindow.OnInsuranceGumpArrived, gumpID, data, true)
				if ok and hideIt then
					GumpsParsing.ToShow[gumpID] = 0
				end
			end
		else
			-- [BUG-091] Intercept custom/non-498 Runic Atlas on Frame-0 before ToShow=1 exposes it in viewport
			local rawWin = GumpData.Gumps[gumpID] and GumpData.Gumps[gumpID].windowName
			local isAtlas = false
			if rawWin and rawWin ~= "" and DoesWindowNameExist(rawWin)
				and Artemis and Artemis.RunebookManager and Artemis.RunebookManager.IsRunicAtlasWindow
			then
				if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("ATLAS_PRE", gumpID, rawWin, "") end
				local okA, resA = pcall(Artemis.RunebookManager.IsRunicAtlasWindow, rawWin, gumpID, GumpData.Gumps[gumpID])
				isAtlas = (okA and resA == true)
				if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("ATLAS_POST", gumpID, rawWin, "atlas=" .. tostring(isAtlas)) end
			end
			if isAtlas then
				GumpsParsing.MarkManagedGump(gumpID, "RunicAtlas")
				GumpsParsing.ToShow[gumpID] = 0
				if Artemis.RunebookManager.StageRawAtlasOffscreen then
					Artemis.RunebookManager.StageRawAtlasOffscreen(rawWin)
				end
				if Artemis.RunebookManager.OnRunicAtlasUpdated then
					pcall(Artemis.RunebookManager.OnRunicAtlasUpdated, gumpID, GumpData.Gumps[gumpID], rawWin)
				end
				GumpsParsing.ToShow[gumpID] = (DoesWindowNameExist(rawWin) and WindowGetShowing(rawWin)) and 1 or 0
			else
				GumpsParsing.ToShow[gumpID] = 1
				local curData = GumpData.Gumps[gumpID]
				local hasReadyContent = (type(curData) == "table")
					and (curData.windowName and curData.windowName ~= "" and DoesWindowNameExist(curData.windowName))
					and (
						(type(curData.Labels) == "table" and next(curData.Labels) ~= nil)
						or (type(curData.Buttons) == "table" and next(curData.Buttons) ~= nil)
						or (type(curData.Images) == "table" and next(curData.Images) ~= nil)
					)
				if hasReadyContent then
					GumpsParsing.ParsedGumps[gumpID] = "OtherGenericGump"
				end
				local cWin = curData and curData.windowName or ""
				if GenericGump and GenericGump.ProbeLog then
					GenericGump.ProbeLog("PARSING_OTHER", gumpID, cWin, "")
				end
				if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.OnOtherGumpArrived then
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("VRM_PRE", gumpID, cWin, "") end
					pcall(Artemis.VeteranReward.OnOtherGumpArrived, gumpID, curData)
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("VRM_POST", gumpID, cWin, "") end
				end
				if Artemis and Artemis.AnimalLore and Artemis.AnimalLore.OnOtherGumpArrived then
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("AL_PRE", gumpID, cWin, "") end
					pcall(Artemis.AnimalLore.OnOtherGumpArrived, gumpID, curData)
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("AL_POST", gumpID, cWin, "") end
				end
				if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnOtherGumpArrived then
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("THN_PRE", gumpID, cWin, "") end
					pcall(Artemis.TreasureHuntNavi.OnOtherGumpArrived, gumpID, curData)
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("THN_POST", gumpID, cWin, "") end
				end
				if Artemis and Artemis.VendorSearch and Artemis.VendorSearch.OnOtherGumpArrived then
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("VS_PRE", gumpID, cWin, "") end
					pcall(Artemis.VendorSearch.OnOtherGumpArrived, gumpID, curData)
					if GenericGump and GenericGump.ProbeLog then GenericGump.ProbeLog("VS_POST", gumpID, cWin, "") end
				end
			end
		end
	end
	-- BUG-107: Clear stale LastGump once processed or destroyed so 60Hz GenericGumpFrame stays 0.00ms idle
	if GenericGump and GenericGump.LastGump and GenericGump.LastGump ~= "" then
		if (not DoesWindowNameExist(GenericGump.LastGump))
			or (GenericGump.GumpsList and GenericGump.GumpsList[GenericGump.LastGump] ~= nil) then
			GenericGump.LastGump = ""
		end
	end
end

function GumpsParsing.DestroyGump(gumpID)
	if not GumpData or not GumpData.Gumps[gumpID] then
		GumpsParsing.ParsedGumps[gumpID] = nil
		GumpsParsing.ToShow[gumpID] = nil
		return
	end
	local windowName = GumpData.Gumps[gumpID].windowName
	if windowName and DoesWindowNameExist(windowName) then
		DestroyWindow(windowName)
	end
	GumpsParsing.ParsedGumps[gumpID] = nil
	GumpsParsing.ToShow[gumpID] = nil
	GumpData.Gumps[gumpID] = nil
	if windowName then
		GenericGump.GumpsList[windowName] = nil
		if Interface and Interface.DestroyWindowOnClose then
			Interface.DestroyWindowOnClose[windowName] = nil
		end
		if Interface and Interface.OnCloseCallBack then
			Interface.OnCloseCallBack[windowName] = nil
		end
	end
end

function GumpsParsing.PressButton(gumpID, buttonID)
	if not GumpData or not GumpData.Gumps[gumpID] or not GumpData.Gumps[gumpID].windowName then
		return
	end
	if GenericGump and GenericGump.NoteProgrammaticClick then
		GenericGump.NoteProgrammaticClick()
	elseif GenericGump then
		GenericGump._LastClickAt = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	end
	local gumpId = WindowGetId(GumpData.Gumps[gumpID].windowName)
	if gumpId and GumpData.Gumps[gumpID].Buttons and GumpData.Gumps[gumpID].Buttons[buttonID] and DoesWindowNameExist(GumpData.Gumps[gumpID].Buttons[buttonID]) then
		GenericGumpOnClicked(gumpId, GumpData.Gumps[gumpID].Buttons[buttonID])
	end
end

function GumpsParsing.TextentryGetText(gumpID, TextentryID)
	if not GumpData or not GumpData.Gumps[gumpID] or not GumpData.Gumps[gumpID].windowName then
		return
	end
	local gumpId = WindowGetId(GumpData.Gumps[gumpID].windowName)
	if gumpId and GumpData.Gumps[gumpID].TextEntry and GumpData.Gumps[gumpID].TextEntry[TextentryID] and DoesWindowNameExist(GumpData.Gumps[gumpID].TextEntry[TextentryID]) then
		return TextEditBoxGetText(GumpData.Gumps[gumpID].TextEntry[TextentryID])
	end
end

function GumpsParsing.ShowHide(timePassed)
	if not GumpData then
		return
	end

	for gumpID, value in pairs(GumpData.Gumps) do
		if GumpData.Gumps[gumpID].windowName and DoesWindowNameExist(GumpData.Gumps[gumpID].windowName) then
			if GumpsParsing.ToShow[gumpID] ~= nil then
				local showGump = GumpsParsing.ToShow[gumpID] == 1
				if showGump ~= WindowGetShowing(GumpData.Gumps[gumpID].windowName) then
					if GenericGump and GenericGump.ProbeLog then
						GenericGump.ProbeLog("SHOWHIDE_PRE", gumpID, GumpData.Gumps[gumpID].windowName, "show=" .. tostring(showGump))
					end
					WindowSetShowing(GumpData.Gumps[gumpID].windowName, showGump)
					if GenericGump and GenericGump.ProbeLog then
						GenericGump.ProbeLog("SHOWHIDE_POST", gumpID, GumpData.Gumps[gumpID].windowName, "show=" .. tostring(showGump))
					end
				end
			end
		end
	end
end

function GumpsParsing.SixMonthsRewardGump()
	local OKButton = { textTid = UO_StandardDialog.TID_OKAY, callback = function() GumpsParsing.PressButton(403, 1) end }
	local cancelButton = { textTid = UO_StandardDialog.TID_CANCEL, callback = function() GumpsParsing.PressButton(403, 2) end }
	local body = WindowUtils.translateMarkup(GetStringFromTid(1076664))

	if DoesWindowNameExist("6MonthsRewardDialog") then
		DestroyWindow("6MonthsRewardDialog")
	end

	local DestroyConfirmWindow = {
		windowName = "6MonthsReward",
		body = body,
		buttons = { OKButton, cancelButton }
	}
	UO_StandardDialog.CreateDialog(DestroyConfirmWindow)
	local w, h = WindowGetDimensions("6MonthsRewardDialog")
	WindowSetDimensions("6MonthsRewardDialog", w, 230)
end

function GumpsParsing.SOSGump(data)
	if not MapCommon or not data or not data.Labels then
		return
	end
	for _, labelData in pairs(data.Labels) do
		for i = 1, #GumpsParsing.SOSTids do
			if labelData.tid == GumpsParsing.SOSTids[i] then
				local sosText = (GenericGump and GenericGump.SafeReplaceTokens and GenericGump.SafeReplaceTokens(labelData.tid, labelData.tidParms))
					or ReplaceTokens(GetStringFromTid(labelData.tid), labelData.tidParms)
				local latVal, latDir, longVal, longDir = GumpsParsing.GetSOSCoords(labelData.tidParms[1])
				local x, y = MapCommon.ConvertToXYMinutes(latVal, longVal, latDir, longDir, 1, 1)
				local sosID = Interface.LastItem

				local TrammelButton = { textTid = 1012000, callback = function() GumpsParsing.CreateSOSWaypoint(sosID, 1, x, y) end }
				local FeluccaButton = { textTid = 1012001, callback = function() GumpsParsing.CreateSOSWaypoint(sosID, 0, x, y) end }
				local cancelButton = { textTid = 3000091 }
				local body = sosText .. L"\n\n" .. GetStringFromTid(1079482) .. L"?"

				if DoesWindowNameExist("SoSDialog") then
					DestroyWindow("SoSDialog")
				end

				local DestroyConfirmWindow = {
					windowName = "SoS",
					titleTid = 1041081,
					body = body,
					buttons = { TrammelButton, FeluccaButton, cancelButton }
				}
				UO_StandardDialog.CreateDialog(DestroyConfirmWindow)
				local w, _ = WindowGetDimensions("SoSDialog")
				WindowSetDimensions("SoSDialog", w, 350)
			end
		end
	end
end

function GumpsParsing.CreateSOSWaypoint(sosID, map, x, y)
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnSOSCoordsParsed then
		pcall(Artemis.TreasureHuntNavi.OnSOSCoordsParsed, sosID, x, y, map)
	end
	if not MapCommon then return end
	local waypointID = UOCreateUserWaypoint(MapCommon.WaypointCustomType, x, y, map, L"Sunken Ship" .. L"_ICON_100010_SCALE_" .. 0.69)
	Interface.SOSWaypoints = Interface.SOSWaypoints or {}
	Interface.SOSWaypoints[sosID] = waypointID
	MapCommon.UpdateWaypoints(MapCommon.ActiveView)
end

----------------------------------------------------------------
-- GumpsParsing Utilities
----------------------------------------------------------------

function GumpsParsing.GetSOSCoords(coords)
	local commaPos = wstring.find(coords, L"[,]")

	local first = wstring.sub(coords, 1, commaPos - 1)
	first = wstring.gsub(first, L"o ", L".")
	first = wstring.gsub(first, L"'", L"")
	first = wstring.gsub(first, L" ", L"")
	local latDir = wstring.sub(first, -1)
	local latVal = wstring.sub(first, 1, -2)

	local second = wstring.sub(coords, commaPos + 3, -1)
	second = wstring.gsub(second, L"o ", L".")
	second = wstring.gsub(second, L"'", L"")
	second = wstring.gsub(second, L" ", L"")

	local longDir = wstring.sub(second, -1)
	local longVal = wstring.sub(second, 1, -2)

	if Interface.DebugMode then
		Debug.Print(latVal .. L"+" .. latDir .. L" - " .. longVal .. L"+" .. longDir)
	end
	return tonumber(latVal), latDir, tonumber(longVal), longDir
end
