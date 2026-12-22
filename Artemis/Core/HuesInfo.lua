----------------------------------------------------------------
-- Artemis Official EC Hue Name Dictionary (BUG-483 / R-01-593)
-- File: Core/HuesInfo.lua
--
-- Shared O(1) lookup table built from official Enhanced Client
-- HuesInfo.lua (all unique Hue IDs; 3 duplicate EC keys merged).
-- Exposes both global `HuesInfo` (official EC compatible) and
-- `Artemis.HuesInfo`.
--
-- Public API:
--   HuesInfo.Data[hueId]                 -> WString (official EC compatible)
--   HuesInfo.Names[hueId]                -> clean English color name (string)
--   HuesInfo.Sources[hueId]              -> origin/source category (string or nil)
--   HuesInfo.GetName(hueId)              -> string or nil
--   HuesInfo.GetSource(hueId)            -> string or nil
--   HuesInfo.FormatHue(hueId, override)  -> "Hue ID : XXX (Name)" or "Hue ID : XXX"
----------------------------------------------------------------

Artemis = Artemis or {}
HuesInfo = HuesInfo or {}
Artemis.HuesInfo = HuesInfo

-- { name, source, officialDataW }
-- All strings are pure ASCII so StringToWString is exact and zero-overhead.
local HUE_ENTRIES = {
	-- SPECIAL
	[0]    = { "Plain Default Color",        nil,                             "Plain Default Color" },
	[1]    = { "Jet Black",                  "Black Dye Tub",                 "Jet Black (Black Dye Tub)" },
	[11]   = { "Sigil Purple",               "Faction Sigil Bug",             "Sigil Purple (Faction Sigil Bug)" },
	[1153] = { "Pure White",                 "AOS Cloth",                     "Pure White (AOS Cloth)" },
	[232]  = { "Crimson Red",                "Crimson Cincture",              "Crimson Red (Crimson Cincture)" },
	[1278] = { "Gauntlet Purple",            "Gauntlets of Nobility",         "Gauntlet Purple (Gauntlets of Nobility)" },
	[1270] = { "Ornate Green",               "Ornate Crown of the Harrower",  "Ornate Green (Ornate Crown of the Harrower)" },
	[1152] = { "Glacial Blue",               "Glacial Staff",                 "Glacial Blue (Glacial Staff)" },
	[250]  = { "Museum Chaos Shield Gold",   nil,                             "Museum Chaos Shield Gold" },
	[1177] = { "Europa Gold",                "Soles of Providence",           "Europa Gold (Soles of Providence)" },
	[1194] = { "Conjurer Red / Bloodwood",   "Conjurer's Garb / Wood",        "Conjurer Red / Bloodwood (Conjurer's Garb / Wood)" },
	[2075] = { "Chaos Red / Abyssal Shadow", "Sign of Chaos / Abyssal Cloth", "Chaos Red / Abyssal Shadow (Sign of Chaos / Abyssal Cloth)" },
	[1174] = { "Amber",                      "Burning Amber",                 "Amber (Burning Amber)" },
	[1426] = { "Ranger Green",               "Ranger Armor",                  "Ranger Green (Ranger Armor)" },

	-- REWARD CLOTH
	[1161] = { "Blaze",                      "Reward Cloth lvl 5",                         "Blaze (Reward Cloth lvl 5)" },
	[1154] = { "Ice Blue",                   "Reward Cloth lvl 5, Plant Pigment",          "Ice Blue (Reward Cloth lvl 5, Plant Pigment)" },
	[1175] = { "Charcoal",                   "Reward Cloth lvl 4 or Plant Pigment",        "Charcoal (Reward Cloth lvl 4 or Plant Pigment)" },
	[1172] = { "Blood Red",                  "Reward Cloth lvl 4",                         "Blood Red (Reward Cloth lvl 4)" },
	[1165] = { "Light Blue",                 "Reward Cloth lvl 3",                         "Light blue (Reward Cloth lvl 3)" },
	[1166] = { "Neon Pink",                  "Reward Cloth lvl 3",                         "Neon Pink (Reward Cloth lvl 3)" },
	[1163] = { "Rare Magenta",               "Reward Cloth lvl 2 or Plant Pigment",        "Rare Magenta (Reward Cloth lvl 2 or Plant Pigment)" },
	[1157] = { "Maroon",                     "Reward Cloth lvl 2",                         "Maroon (Reward Cloth lvl 2)" },
	[1164] = { "Navy Green",                 "Reward Cloth lvl 1",                         "Navy Green (Reward Cloth lvl 1)" },
	[1162] = { "Dark Teal",                  "Reward Cloth lvl 1",                         "Dark Teal (Reward Cloth lvl 1)" },
	[1160] = { "Serpent Green",              "Reward Cloth lvl 1",                         "Serpent Green (Reward Cloth lvl 1)" },
	[1155] = { "Green",                      "Reward Cloth lvl 1",                         "Green (Reward Cloth lvl 1)" },

	-- NEON PIGMENTS
	[1150] = { "Luna White",                 "Neon Pigment, Reward Cloth lvl 5, Plant Pigment", "Luna White (Neon Pigment, Reward Cloth lvl 5, Plant Pigment)" },
	[1167] = { "Dryad Green",                "Neon Pigment or Reward Cloth lvl 4",              "Dryad Green (Neon Pigment or Reward Cloth lvl 4)" },
	[33]   = { "Berserker Red",              "Neon Pigment",                                    "Berserker Red (Neon Pigment)" },
	[1281] = { "Paragon Gold",               "Neon Pigment",                                    "Paragon Gold (Neon Pigment)" },
	[1420] = { "Nox Green",                  "Neon Pigment",                                    "Nox Green (Neon Pigment)" },
	[1359] = { "Fire Orange",                "Neon Pigment",                                    "Fire Orange (Neon Pigment)" },
	[1644] = { "Rum Red",                    "Neon Pigment",                                    "Rum Red (Neon Pigment)" },
	[1266] = { "Invulnerability Blue",       "Neon Pigment",                                    "Invulnerability Blue (Neon Pigment)" },
	[1158] = { "Violet Courage Purple",      "Neon Pigment or Reward Cloth lvl 2",              "Violet Courage Purple (Neon Pigment or Reward Cloth lvl 2)" },
	[1109] = { "Shadow Dancer Black",        "Neon Pigment",                                    "Shadow Dancer Black (Neon Pigment)" },

	-- METAL PIGMENTS
	[2401] = { "Faded Coal",                 "Metal Pigment",          "Faded Coal (Metal Pigment)" },
	[2410] = { "Coal",                       "Metal Pigment",          "Coal (Metal Pigment)" },
	[2415] = { "Faded Gold",                 "Metal Pigment",          "Faded Gold (Metal Pigment)" },
	[2421] = { "Storm Bronze",               "Metal Pigment",          "Storm Bronze (Metal Pigment)" },
	[2426] = { "Rose",                       "Metal Pigment",          "Rose (Metal Pigment)" },
	[2411] = { "Midnight Coal",              "Metal Pigment",          "Midnight Coal (Metal Pigment)" },
	[2420] = { "Faded Bronze",               "Metal Pigment",          "Faded Bronze (Metal Pigment)" },
	[2425] = { "Faded Rose / Agapite",       "Metal Pigment / Metal",  "Faded Rose / Agapite (Metal Pigment / Metal)" },
	[2430] = { "Deep Rose",                  "Metal Pigment",          "Deep Rose (Metal Pigment)" },

	-- LESSER NEON PIGMENTS
	[325]  = { "Fresh Plum",                 "Lesser Neon Pigment",    "Fresh Plum (Lesser Neon Pigment)" },
	[1001] = { "Silver",                     "Lesser Neon Pigment",    "Silver (Lesser Neon Pigment)" },
	[1008] = { "Deep Brown",                 "Lesser Neon Pigment",    "Deep Brown (Lesser Neon Pigment)" },
	[1050] = { "Burnt Brown",                "Lesser Neon Pigment",    "Burnt Brown (Lesser Neon Pigment)" },
	[456]  = { "Light Green",                "Lesser Neon Pigment",    "Light Green (Lesser Neon Pigment)" },
	[1209] = { "Fresh Rose",                 "Lesser Neon Pigment",    "Fresh Rose (Lesser Neon Pigment)" },
	[591]  = { "Pale Blue",                  "Lesser Neon Pigment",    "Pale Blue (Lesser Neon Pigment)" },
	[551]  = { "Noble Gold",                 "Lesser Neon Pigment",    "Noble Gold (Lesser Neon Pigment)" },
	[46]   = { "Pale Orange",                "Lesser Neon Pigment",    "Pale Orange (Lesser Neon Pigment)" },
	[5]    = { "Chaos Blue",                 "Lesser Neon Pigment",    "Chaos Blue (Lesser Neon Pigment)" },

	-- HAOCHI PIGMENTS
	[1108] = { "Ninja Black",                "Haochi Pigment",                      "Ninja Black (Haochi Pigment)" },
	[1156] = { "Midnight Blue",              "Haochi Pigment or Reward Cloth lvl 4", "Midnight Blue (Haochi Pigment or Reward Cloth lvl 4)" },
	[1148] = { "Dark Reddish-Brown",         "Haochi Pigment",                      "Dark Reddish-Brown (Haochi Pigment)" },
	[1801] = { "Smoky Gold",                 "Haochi Pigment",                      "Smoky Gold (Haochi Pigment)" },
	[1000] = { "Ghost's Gray",               "Haochi Pigment",                      "Ghost's Gray (Haochi Pigment)" },
	[1196] = { "Olive",                      "Haochi Pigment",                      "Olive (Haochi Pigment)" },
	[1173] = { "Emerald",                    "Haochi Pigment or Reward Cloth lvl 2", "Emerald (Haochi Pigment or Reward Cloth lvl 2)" },
	[1195] = { "Ocean Blue",                 "Haochi Pigment",                      "Ocean Blue (Haochi Pigment)" },
	[1168] = { "Pretty Pink",                "Haochi Pigment or Reward Cloth lvl 3", "Pretty Pink (Haochi Pigment or Reward Cloth lvl 3)" },
	[1169] = { "Yellow",                     "Haochi Pigment or Reward Cloth lvl 3", "Yellow (Haochi Pigment or Reward Cloth lvl 3)" },

	-- PLANT PIGMENTS
	[2217] = { "Dark Yellow",                "Plant Pigment",          "Dark Yellow (Plant Pigment)" },
	[56]   = { "Ice Yellow",                 "Plant Pigment",          "Ice Yellow (Plant Pigment)" },
	[261]  = { "Ice Green",                  "Plant Pigment",          "Ice Green (Plant Pigment)" },
	[1425] = { "Dark Green",                 "Plant Pigment",          "Dark Green (Plant Pigment)" },
	[1317] = { "Dark Blue",                  "Plant Pigment",          "Dark Blue (Plant Pigment)" },
	[1509] = { "Dark Orange",                "Plant Pigment",          "Dark Orange (Plant Pigment)" },
	[346]  = { "Ice Orange",                 "Plant Pigment",          "Ice Orange (Plant Pigment)" },
	[1254] = { "Dark Purple",                "Plant Pigment",          "Dark Purple (Plant Pigment)" },
	[511]  = { "Ice Purple",                 "Plant Pigment",          "Ice Purple (Plant Pigment)" },
	[1141] = { "Dark Red",                   "Plant Pigment",          "Dark Red (Plant Pigment)" },
	[335]  = { "Ice Red",                    "Plant Pigment",          "Ice Red (Plant Pigment)" },
	[746]  = { "Off White",                  "Plant Pigment",          "Off White (Plant Pigment)" },
	[1105] = { "Ice Black",                  "Plant Pigment",          "Ice Black (Plant Pigment)" },
	[2422] = { "Metal",                      "Plant Pigment",          "Metal (Plant Pigment)" },
	[2101] = { "Plain",                      "Plant Pigment",          "Plain (Plant Pigment)" },
	[2125] = { "Yellow",                     "Plant Pigment",          "Yellow (Plant Pigment)" },
	[2128] = { "Green",                      "Plant Pigment",          "Green (Plant Pigment)" },
	[2122] = { "Blue",                       "Plant Pigment",          "Blue (Plant Pigment)" },
	[1128] = { "Orange",                     "Plant Pigment",          "Orange (Plant Pigment)" },
	[15]   = { "Purple",                     "Plant Pigment",          "Purple (Plant Pigment)" },
	[1652] = { "Red",                        "Plant Pigment",          "Red (Plant Pigment)" },
	[341]  = { "Rare Pink",                  "Plant Pigment",          "Rare Pink (Plant Pigment)" },
	[391]  = { "Rare Aqua",                  "Plant Pigment",          "Rare Aqua (Plant Pigment)" },
	[1358] = { "Rare Fire Red",              "Plant Pigment",          "Rare Fire Red (Plant Pigment)" },
	[253]  = { "Bright Yellow",              "Plant Pigment",          "Bright Yellow (Plant Pigment)" },
	[671]  = { "Bright Green",               "Plant Pigment",          "Bright Green (Plant Pigment)" },
	[1310] = { "Bright Blue",                "Plant Pigment",          "Bright Blue (Plant Pigment)" },
	[1501] = { "Bright Orange",              "Plant Pigment",          "Bright Orange (Plant Pigment)" },
	[316]  = { "Bright Purple",              "Plant Pigment",          "Bright Purple (Plant Pigment)" },
	[1646] = { "Bright Red",                 "Plant Pigment",          "Bright Red (Plant Pigment)" },

	-- METALS / LEATHER / WOOD / SPECIAL PIGMENTS
	[2413] = { "Copper",                     "Metal",                       "Copper (Metal)" },
	[2213] = { "Gold",                       "Metal",                       "Gold (Metal)" },
	[2418] = { "Bronze",                     "Metal",                       "Bronze (Metal)" },
	[2419] = { "Dull Copper",                "Metal",                       "Dull Copper (Metal)" },
	[2406] = { "Shadow",                     "Metal",                       "Shadow (Metal)" },
	[2207] = { "Verite",                     "Metal",                       "Verite (Metal)" },
	[2219] = { "Valorite",                   "Metal",                       "Valorite (Metal)" },
	[2117] = { "Horned",                     "Leather",                     "Horned (Leather)" },
	[2129] = { "Barbed",                     "Leather",                     "Barbed (Leather)" },
	[2220] = { "Spined",                     "Leather",                     "Spined (Leather)" },
	[2010] = { "Oak",                        "Wood",                        "Oak (Wood)" },
	[1191] = { "Ash",                        "Wood",                        "Ash (Wood)" },
	[1192] = { "Yew",                        "Wood",                        "Yew (Wood)" },
	[1193] = { "Heartwood",                  "Wood",                        "Heartwood (Wood)" },
	[1151] = { "Frostwood",                  "Reward Cloth lvl 5 or Wood",  "Frostwood (Reward Cloth lvl 5 or Wood)" },
	[1936] = { "Hunter Green",               nil,                           "Hunter Green" },
	[1951] = { "Lavender",                   nil,                           "Lavender" },
	[1964] = { "Phoenix Red / Vibrant Crimson", nil,                        "Phoenix Red/Vibrant Crimson" },
	[1983] = { "Slate Blue",                 nil,                           "Slate Blue" },
	[1944] = { "Polished Bronze",            nil,                           "Polished Bronze" },
	[1929] = { "Deep Violet",                nil,                           "Deep Violet" },
	[1979] = { "Black and Green",            nil,                           "Black and Green" },
	[1916] = { "Glossy Blue",                nil,                           "Glossy Blue" },
	[1960] = { "Shadowy Blue",               nil,                           "Shadowy Blue" },
	[1930] = { "Gleaming Fuchsia",           nil,                           "Gleaming Fuchsia" },
	[1967] = { "Aura of Amber",              nil,                           "Aura of Amber" },
	[1992] = { "Murky Seagreen",             nil,                           "Murky Seagreen" },
	[1919] = { "Glossy Fuchsia",             nil,                           "Glossy Fuchsia" },
	[1939] = { "Deep Blue",                  nil,                           "Deep Blue" },
	[1970] = { "Vibrant Seagreen",           nil,                           "Vibrant Seagreen" },
	[1989] = { "Murky Amber",                nil,                           "Murky Amber" },
	[1910] = { "Reflective Shadow",          nil,                           "Reflective Shadow" },
	[2720] = { "Mother of Pearl",            nil,                           "Mother of Pearl" },
	[2723] = { "Star Blue",                  nil,                           "Star Blue" },
	[1923] = { "Liquid Sunshine",            nil,                           "Liquid Sunshine" },
	[2068] = { "Dark Void",                  nil,                           "Dark Void" },
}

HuesInfo.Data    = {}
HuesInfo.Names   = {}
HuesInfo.Sources = {}

local function ToWideAscii(str)
	if StringToWString then
		return StringToWString(str)
	end
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return str
end

for hueId, rec in pairs(HUE_ENTRIES) do
	HuesInfo.Names[hueId] = rec[1]
	if rec[2] ~= nil then
		HuesInfo.Sources[hueId] = rec[2]
	end
	HuesInfo.Data[hueId] = ToWideAscii(rec[3])
end

function HuesInfo.GetName(hueId)
	local h = tonumber(hueId)
	if not h then return nil end
	h = math.floor(h)
	return HuesInfo.Names[h]
end

function HuesInfo.GetSource(hueId)
	local h = tonumber(hueId)
	if not h then return nil end
	h = math.floor(h)
	return HuesInfo.Sources[h]
end

function HuesInfo.FormatHue(hueId, overrideName)
	local h = tonumber(hueId) or 0
	h = math.floor(h)
	local name = nil
	if overrideName ~= nil and overrideName ~= "" then
		name = tostring(overrideName)
	else
		name = HuesInfo.Names[h]
	end
	if name and name ~= "" then
		return string.format("Hue ID : %d (%s)", h, name)
	end
	return string.format("Hue ID : %d", h)
end
