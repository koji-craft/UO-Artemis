----------------------------------------------------------------
-- UO_Artemis: SkillsInfo.lua
-- Modern Flat-Dark Skill Details & Training Guide Window
----------------------------------------------------------------

SkillsInfo = {}
SkillsInfo.DisplaySkill = 1

local function W(text)
	if Artemis and Artemis.W then
		return Artemis.W(text)
	end
	if type(text) == "wstring" then
		return text
	end
	return StringToWString(tostring(text or ""))
end

OFFSET_TITLE  = 1
OFFSET_DESC   = 2
OFFSET_REQ    = 3
OFFSET_DIRECT = 4
OFFSET_INTER  = 5
OFFSET_AUTO   = 6
OFFSET_MORE   = 7
OFFSET_CLASS  = 8

TID_WINDOW_NAME = 1078584
TID_REQUIRES    = 1078597
TID_DIRECT      = 1078598
TID_INTERACTIVE = 1078599
TID_AUTOMATIC   = 1078600
TID_MORE        = 1078601
TID_REQ_NOTHING = 1078611

local skillInfo = {
	{1002000, 1078612, 1078613, 0, 1078614, 1078615, 1078616, L"Alchemist"},       -- 1: Alchemy
	{1002004, 1078623, 0, 1078624, 0, 1078625, 1078626, L"Biologist"},             -- 2: Anatomy
	{1002007, 1078627, 0, 1078628, 0, 1078629, 1078630, L"Naturalist"},            -- 3: Animal Lore
	{1002010, 1078631, 0, 1078632, 0, 0, 1078633, L"Tamer"},                       -- 4: Animal Taming
	{1002029, 1078634, 1078635, 0, 1078636, 0, 1078637, L"Archer"},                -- 5: Archery
	{1002034, 1078638, 0, 1078639, 0, 1078640, 1078641, L"Weapon Master"},         -- 6: Arms Lore
	{1002040, 1078642, 0, 1078643, 0, 0, 1078644, L"Beggar"},                      -- 7: Begging
	{1044296, 1078645, 1078646, 0, 1078647, 0, 1078648, L"Blacksmith"},            -- 8: Blacksmithy
	{1044112, 1078649, 1078650, 0, 1078651, 0, 1078652, L"Samurai"},               -- 9: Bushido
	{1002050, 1078653, 1078654, 0, 1078655, 0, 1078656, L"Explorer"},              -- 10: Camping
	{1002054, 1078657, 1078658, 0, 1078659, 0, 1078660, L"Carpenter"},             -- 11: Carpentry
	{1002057, 1078661, 1078662, 0, 1078663, 0, 1078664, L"Cartographer"},          -- 12: Cartography
	{1044111, 1078665, 1078666, 0, 1078667, 0, 1078668, L"Paladin"},               -- 13: Chivalry
	{1002063, 1078669, 1078670, 0, 1078671, 0, 1078672, L"Chef"},                  -- 14: Cooking
	{1002065, 1078673, 0, 1078674, 0, 0, 1078675, L"Scout"},                       -- 15: Detecting Hidden
	{1044075, 1078676, 1078677, 1078678, 0, 0, 1078679, L"Demoralizer"},           -- 16: Discordance
	{1044076, 1078680, 0, 1078681, 0, 1078682, 1078683, L"Scholar"},               -- 17: Evaluating Intelligence
	{1002073, 1002074, 1078685, 0, 1078686, 0, 1078687, L"Fencer"},                -- 18: Fencing
	{1002076, 1078692, 1078693, 0, 1078694, 0, 1078695, L"Fisherman"},             -- 19: Fishing
	{1015156, 1078688, 1078689, 0, 1078690, 0, 1078691, L"Bowyer"},                -- 20: Fletching
	{1044110, 1078696, 0, 0, 0, 1078697, 1078698, L"Driven"},                      -- 21: Focus
	{1002078, 1078699, 0, 1078700, 0, 0, 1078701, L"Detective"},                   -- 22: Forensic Evaluation
	{1002082, 1078702, 0, 0, 1078703, 0, 1078704, L"Healer"},                      -- 23: Healing
	{1002086, 1078705, 1078706, 0, 1078707, 0, 1078708, L"Shepherd"},              -- 24: Herding
	{1002088, 1078709, 0, 1078710, 0, 0, 1078711, L"Shade"},                       -- 25: Hiding
	{1079712, 1079715, 1095248, 0, 1079720, 0, 1079723, L"Artificer"},             -- 26: Imbuing
	{1002090, 1078712, 1078713, 1078714, 1078715, 1078716, 1078717, L"Scribe"},    -- 27: Inscription
	{1002094, 1078718, 0, 1078719, 0, 0, 1078720, L"Merchant"},                    -- 28: Item Identification
	{1002097, 1078721, 1078722, 0, 1078723, 0, 1078724, L"Infiltrator"},           -- 29: Lockpicking
	{1002100, 1078725, 1078726, 0, 1078727, 1078728, 1078729, L"Lumberjack"},      -- 30: Lumberjacking
	{1002102, 1078730, 1078731, 0, 1078732, 0, 1078733, L"Armsman"},               -- 31: Mace Fighting
	{1002106, 1078734, 1078735, 0, 1078736, 0, 1078737, L"Mage"},                  -- 32: Magery
	{1044086, 1078742, 0, 0, 0, 1078743, 1078744, L"Warder"},                      -- 33: Resisting Spells
	{1044106, 1078738, 0, 1078739, 0, 1078740, 1078741, L"Stoic"},                 -- 34: Meditation
	{1002111, 1078745, 1078746, 0, 1078747, 0, 1078748, L"Miner"},                 -- 35: Mining
	{1002116, 1078749, 1078750, 0, 1078751, 0, 1078752, L"Bard"},                  -- 36: Musicianship
	{1079711, 1079714, 1095247, 0, 1079719, 0, 1079722, L"Mystic"},                -- 37: Mysticism
	{1044109, 1078753, 1078754, 0, 1078755, 0, 1078756, L"Necromancer"},           -- 38: Necromancy
	{1044113, 1078757, 1078758, 0, 1078759, 0, 1078760, L"Ninja"},                 -- 39: Ninjitsu
	{1002118, 1078761, 1078762, 0, 1078763, 0, 1078764, L"Duelist"},               -- 40: Parrying
	{1002120, 1078765, 1078766, 1078767, 0, 0, 1078768, L"Pacifier"},              -- 41: Peacemaking
	{1002122, 1078769, 1078770, 1078771, 0, 1078772, 1078773, L"Assassin"},        -- 42: Poisoning
	{1002125, 1078774, 1078775, 1078776, 0, 0, 1078777, L"Rouser"},                -- 43: Provocation
	{1002136, 1078778, 0, 1078779, 0, 0, 1078780, L"Trap Specialist"},             -- 44: Remove Trap
	{1002138, 1078781, 0, 0, 1078782, 0, 1078783, L"Spy"},                         -- 45: Snooping
	{1044114, 1078784, 1078785, 0, 1078786, 0, 1078787, L"Arcanist"},              -- 46: Spellweaving
	{1002140, 1078788, 0, 1078789, 0, 1078790, 1078791, L"Medium"},                -- 47: Spirit Speak
	{1002142, 1078792, 0, 1078793, 0, 0, 1078794, L"Pickpocket"},                  -- 48: Stealing
	{1044107, 1078795, 1078856, 1078796, 0, 1078805, 1078797, L"Rogue"},           -- 49: Stealth
	{1002151, 1078798, 1078799, 0, 1078800, 0, 1078801, L"Swordsman"},             -- 50: Swordsmanship
	{1044087, 1078802, 0, 0, 0, 1078803, 1078804, L"Tactician"},                   -- 51: Tactics
	{1002155, 1078806, 1078807, 0, 1078808, 0, 1078809, L"Tailor"},                -- 52: Tailoring
	{1002160, 1078810, 0, 1078811, 0, 0, 1078812, L"Preagustator"},                -- 53: Taste Identification
	{1079713, 1079716, 1095249, 0, 1079721, 0, 1079724, L"Bladeweaver"},           -- 54: Throwing
	{1002162, 1078813, 1078814, 0, 1078815, 0, 1078816, L"Tinker"},                -- 55: Tinkering
	{1002165, 1078817, 0, 1078818, 0, 0, 1078819, L"Ranger"},                      -- 56: Tracking
	{1002167, 1078820, 1078821, 0, 1078822, 0, 1078823, L"Veterinarian"},          -- 57: Veterinary
	{1002169, 1078824, 0, 0, 1078825, 0, 1078826, L"Wrestler"},                    -- 58: Wrestling
}

function SkillsInfo.Initialize()
	local this = "SkillsInfo"
	if DoesWindowNameExist(this .. "Border") then
		WindowSetTintColor(this .. "Border", 58, 78, 108)
		WindowSetAlpha(this .. "Border", 0.96)
	end
	if DoesWindowNameExist(this .. "BG") then
		WindowSetTintColor(this .. "BG", 11, 15, 25)
		WindowSetAlpha(this .. "BG", 0.94)
	end
	if DoesWindowNameExist(this .. "HeaderBG") then
		WindowSetTintColor(this .. "HeaderBG", 18, 25, 38)
		WindowSetAlpha(this .. "HeaderBG", 0.96)
	end
	if DoesWindowNameExist(this .. "Accent") then
		WindowSetTintColor(this .. "Accent", 56, 189, 248)
		WindowSetAlpha(this .. "Accent", 0.95)
	end

	local closeBtn = this .. "CloseBtn"
	if DoesWindowNameExist(closeBtn) then
		if DoesWindowNameExist(closeBtn .. "Label") then
			LabelSetText(closeBtn .. "Label", L"")
			WindowSetShowing(closeBtn .. "Label", false)
		end
		if DoesWindowNameExist(closeBtn .. "Icon") then
			DynamicImageSetTexture(closeBtn .. "Icon", "ui_icon_sysmon_close", 0, 0)
			DynamicImageSetTextureDimensions(closeBtn .. "Icon", 64, 64)
			DynamicImageSetTextureScale(closeBtn .. "Icon", 1.0)
			WindowSetDimensions(closeBtn .. "Icon", 16, 16)
			WindowSetShowing(closeBtn .. "Icon", true)
		end
		if DoesWindowNameExist(closeBtn .. "BG") then
			WindowSetTintColor(closeBtn .. "BG", 52, 20, 24)
			WindowSetAlpha(closeBtn .. "BG", 0.92)
		end
		if DoesWindowNameExist(closeBtn .. "Border") then
			WindowSetTintColor(closeBtn .. "Border", 175, 68, 76)
			WindowSetAlpha(closeBtn .. "Border", 0.95)
		end
		if Artemis and Artemis.UI and Artemis.UI.Buttons then
			Artemis.UI.Buttons[closeBtn] = {
				name           = closeBtn,
				icon           = "ui_icon_sysmon_close",
				iconSize       = 16,
				iconSourceSize = 64,
				style          = "danger",
				bg             = { r = 52, g = 20, b = 24, a = 0.92 },
				border         = { r = 175, g = 68, b = 76, a = 0.95 },
				hoverBg        = { r = 90, g = 28, b = 34, a = 0.98 },
				hoverBorder    = { r = 255, g = 110, b = 120, a = 1.0 },
				tooltip        = "スキル詳細ガイドを閉じる",
				onClick        = function() SkillsInfo.Close() end,
			}
		end
	end

	WindowUtils.RestoreWindowPosition(this)
end

function SkillsInfo.Close()
	if DoesWindowNameExist("SkillsInfo") then
		WindowSetShowing("SkillsInfo", false)
	end
end

function SkillsInfo.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	WindowUtils.SaveWindowPosition("SkillsInfo")
end

local CHILD_LABELS = {
	"SkillDesc",
	"RequirementsLbLTitle", "RequirementsLbLDescription",
	"DirectLbLTitle", "DirectLbLDescription",
	"InterLbLTitle", "InterLbLDescription",
	"AutoLbLTitle", "AutoLbLDescription",
	"TtleLbLTitle", "TtleLbLDescription",
	"MoreLbLTitle", "MoreLbLDescription",
	"TrainLbLTitle", "TrainLbLDescription",
	"SatLbLTitle", "SatLbLDescription",
	"GolLbLTitle", "GolLbLDescription",
}

function SkillsInfo.ClearGump()
	local this = "SkillsInfo"
	if DoesWindowNameExist(this .. "Title") then
		LabelSetText(this .. "Title", L"")
	end
	if DoesWindowNameExist("SkillInfoTextWindowScrollChildText") then
		WindowSetDimensions("SkillInfoTextWindowScrollChildText", 364, 0)
	end
	for _, suffix in ipairs(CHILD_LABELS) do
		if DoesWindowNameExist(this .. suffix) then
			DestroyWindow(this .. suffix)
		end
	end
	if DoesWindowNameExist("SkillInfoTextWindow") then
		ScrollWindowUpdateScrollRect("SkillInfoTextWindow")
	end
end

local TITLE_FONT_SCALE = 0.80
local BODY_FONT_SCALE  = 0.76
local CONTENT_SCREEN_W = 364

local function CleanTidText(tid)
	if not tid or tid == 0 or not GetStringFromTid then return L"" end
	local raw = GetStringFromTid(tid)
	if not raw then return L"" end
	local cleaned = wstring.gsub(raw, L"%s*~[^~]+~", L"")
	cleaned = wstring.gsub(cleaned, L"~[^~]+~", L"")
	if WindowUtils and WindowUtils.translateMarkup then
		cleaned = WindowUtils.translateMarkup(cleaned)
	end
	return cleaned
end

local function CreateScaledBlock(parent, winName, templateName, textWStr, fontScale, yOffset)
	local uiScale   = (InterfaceCore and InterfaceCore.scale) or 1.0
	local unscaledW = math.floor(CONTENT_SCREEN_W / fontScale + 0.5)

	CreateWindowFromTemplate(winName, templateName, parent)
	LabelSetFont(winName, "UO_DefaultText", WindowUtils and WindowUtils.FONT_DEFAULT_TEXT_LINESPACING or 18)
	WindowSetDimensions(winName, unscaledW, 0)
	LabelSetText(winName, textWStr or L"")

	local _, textH = LabelGetTextDimensions(winName)
	local _, winH  = WindowGetDimensions(winName)
	local unscaledH = math.max(tonumber(textH) or 0, tonumber(winH) or 0, 18)
	WindowSetDimensions(winName, unscaledW, unscaledH + 2)
	WindowSetScale(winName, fontScale * uiScale)

	WindowClearAnchors(winName)
	WindowAddAnchor(winName, "topleft", parent, "topleft", 0, yOffset)

	local screenH = math.ceil((unscaledH + 2) * fontScale)
	return screenH
end

local function AppendSection(parent, curY, namePrefix, titleWStr, bodyWStr, topGap)
	local tName = "SkillsInfo" .. namePrefix .. "Title"
	local dName = "SkillsInfo" .. namePrefix .. "Description"
	local y = curY + (topGap or 10)

	local th = CreateScaledBlock(parent, tName, "LabelTitle", titleWStr, TITLE_FONT_SCALE, y)
	y = y + th + 3

	local dh = CreateScaledBlock(parent, dName, "LabelDescription", bodyWStr, BODY_FONT_SCALE, y)
	y = y + dh

	return y
end

function SkillsInfo.UpdateGump(DisplaySkill)
	if not DoesWindowNameExist("SkillsInfo") then
		pcall(CreateWindow, "SkillsInfo", true)
	end
	SkillsInfo.ClearGump()
	local this = "SkillsInfo"
	local index = tonumber(DisplaySkill) or 1
	local info = skillInfo[index]
	if not info then return end

	WindowSetShowing(this, true)

	local title  = info[OFFSET_TITLE]
	local desc   = info[OFFSET_DESC]
	local req    = info[OFFSET_REQ]
	local direct = info[OFFSET_DIRECT]
	local inter  = info[OFFSET_INTER]
	local auto   = info[OFFSET_AUTO]
	local ttle   = info[OFFSET_CLASS]

	local path = "./UserInterface/" .. tostring(SystemData.Settings.Interface.customUiName or "Artemis") .. "/SkillTraining/"
	if SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_JPN then
		path = path .. "JPN/"
	elseif SystemData.Settings.Language.type == SystemData.Settings.Language.LANGUAGE_CHINESE_TRADITIONAL then
		path = path .. "CHT/"
	else
		path = path .. "ENU/"
	end
	local train = LoadTextFile(path .. "skill" .. index .. ".txt")

	local uiScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	local titleW = CleanTidText(title)
	if DoesWindowNameExist(this .. "Title") then
		WindowSetDimensions(this .. "Title", math.floor(356 / TITLE_FONT_SCALE + 0.5), 24)
		WindowSetScale(this .. "Title", TITLE_FONT_SCALE * uiScale)
		LabelSetFont(this .. "Title", "UO_DefaultText", WindowUtils and WindowUtils.FONT_DEFAULT_TEXT_LINESPACING or 18)
		LabelSetText(this .. "Title", W("スキル詳細ガイド: ") .. titleW)
	end

	local parent = "SkillInfoTextWindowScrollChildText"
	local totalH = 0

	local descH = CreateScaledBlock(parent, this .. "SkillDesc", "LabelDescription", CleanTidText(desc), BODY_FONT_SCALE, 0)
	totalH = totalH + descH

	local reqTid = (req and req ~= 0) and req or TID_REQ_NOTHING
	local reqTitle = CleanTidText(TID_REQUIRES)
	totalH = AppendSection(parent, totalH, "RequirementsLbL", reqTitle, CleanTidText(reqTid), 10)

	if direct and direct ~= 0 then
		totalH = AppendSection(parent, totalH, "DirectLbL", CleanTidText(TID_DIRECT), CleanTidText(direct), 10)
	end

	if inter and inter ~= 0 then
		totalH = AppendSection(parent, totalH, "InterLbL", CleanTidText(TID_INTERACTIVE), CleanTidText(inter), 10)
	end

	if auto and auto ~= 0 then
		totalH = AppendSection(parent, totalH, "AutoLbL", CleanTidText(TID_AUTOMATIC), CleanTidText(auto), 10)
	end

	if ttle then
		totalH = AppendSection(parent, totalH, "TtleLbL", W("習得称号 (Title):"), ttle, 10)
	end

	if train then
		local trainW = (type(train) == "string") and W(train) or train
		totalH = AppendSection(parent, totalH, "TrainLbL", CleanTidText(1155272), trainW, 12)
	end

	local w = WindowGetDimensions(parent)
	WindowSetDimensions(parent, w or CONTENT_SCREEN_W, totalH + 14)
	ScrollWindowSetOffset("SkillInfoTextWindow", 0)
	ScrollWindowUpdateScrollRect("SkillInfoTextWindow")
end
