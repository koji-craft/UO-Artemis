----------------------------------------------------------------
-- Global Variables
----------------------------------------------------------------

LegacyRunebookLoader = {}

function LegacyRunebookLoader.Initialize()
	if GGManager and GGManager.WindowName then
		GGManager.WindowName[89] = "LEGACY_Runebook_GUMP"
		GGManager.WindowName[9311] = "LEGACY_Runebook_GUMP"
	end
end

function LegacyRunebookLoader.ReloadSettings()
	if GGManager and GGManager.WindowName then
		GGManager.WindowName[89] = "LEGACY_Runebook_GUMP"
		GGManager.WindowName[9311] = "LEGACY_Runebook_GUMP"
	end
end
