----------------------------------------------------------------
-- Artemis Modern HuePickerWindow (R-02)
-- Native Dye Tub Color Picker with:
--   - 200-color (20x10) zero-destroy swatch grid pool
--   - 5-step brightness segment selector (1..5)
--   - Live hover preview (swatch + Hue # + RGB + preset name)
--   - In-world Eyedropper (RequestTargetInfo -> Hue #1..999)
--   - 12 curated popular presets (Plant / Pigment / Special)
--   - Full 7-theme auto adaptation & JP/EN localization
----------------------------------------------------------------

Artemis = Artemis or {}
HuePickerWindow = {}

local W = function(s)
	if Artemis and Artemis.W then return Artemis.W(s) end
	return StringToWString(tostring(s or ""))
end

HuePickerWindow.NUM_COLORS     = 200
HuePickerWindow.COLORS_PER_ROW = 20
HuePickerWindow.SWATCH_SIZE    = 18
HuePickerWindow.SWATCH_GAP     = 2

HuePickerWindow.Instances      = {}
HuePickerWindow.ActiveWindows  = {}
HuePickerWindow.EyedropperWin  = nil
HuePickerWindow.LastOpenedWin  = nil
HuePickerWindow.LISTENER_WIN   = "ArtemisHueEyedropperListener"

HuePickerWindow.BRIGHTNESS_STEPS = {
	{ idx = 1, label = "1 最明" },
	{ idx = 2, label = "2 明るめ" },
	{ idx = 3, label = "3 標準" },
	{ idx = 4, label = "4 暗め" },
	{ idx = 5, label = "5 最暗" },
}

HuePickerWindow.PRESETS = {
	{ hue = 671, name = "Bright Green",   cat = "植物" },
	{ hue = 253, name = "Bright Yellow",  cat = "植物" },
	{ hue = 316, name = "Bright Purple",  cat = "植物" },
	{ hue = 341, name = "Rare Pink",      cat = "植物" },
	{ hue = 391, name = "Rare Aqua",      cat = "植物" },
	{ hue = 325, name = "Fresh Plum",     cat = "顔料" },
	{ hue = 591, name = "Pale Blue",      cat = "顔料" },
	{ hue = 551, name = "Noble Gold",     cat = "顔料" },
	{ hue = 5,   name = "Chaos Blue",     cat = "顔料" },
	{ hue = 33,  name = "Berserker Red",  cat = "顔料" },
	{ hue = 11,  name = "Sigil Purple",   cat = "特殊" },
	{ hue = 232, name = "Crimson Red",    cat = "特殊" },
}

local PRESET_LOOKUP = {}
for i = 1, #HuePickerWindow.PRESETS do
	local p = HuePickerWindow.PRESETS[i]
	PRESET_LOOKUP[p.hue] = p
end

----------------------------------------------------------------
-- Helper: Safe Hue RGBA Lookup & Theme Tokens
----------------------------------------------------------------
local function GetHueRGB(hueId)
	local h = tonumber(hueId) or 0
	if h <= 0 then
		return 232, 236, 244
	end
	if type(HueRGBAValue) == "function" then
		local ok, r, g, b = pcall(HueRGBAValue, h)
		if ok and r ~= nil and g ~= nil and b ~= nil then
			return math.floor(tonumber(r) or 255), math.floor(tonumber(g) or 255), math.floor(tonumber(b) or 255)
		end
	end
	return 200, 210, 225
end

local function GetTheme()
	local T = (Artemis and Artemis.Theme and Artemis.Theme.GetTokens and Artemis.Theme.GetTokens()) or nil
	if T then return T end
	return {
		WindowBG       = { 17, 22, 34 },
		HeaderBG       = { 13, 18, 28 },
		PanelBG        = { 23, 30, 46 },
		CardBG         = { 29, 38, 58 },
		Border         = { 58, 78, 118 },
		WindowAccent   = { 77, 141, 255 },
		BtnBG          = { 28, 36, 54 },
		BtnHoverBG     = { 44, 62, 96 },
		TextPrimary    = { 238, 243, 251 },
		TextSecondary  = { 159, 176, 204 },
		IsLightTheme   = false,
	}
end

local function Tint(win, col, alpha)
	if not DoesWindowNameExist(win) or not col then return end
	WindowSetTintColor(win, col[1] or 255, col[2] or 255, col[3] or 255)
	if alpha ~= nil then
		WindowSetAlpha(win, alpha)
	end
end

local function SetLabelColorSafe(win, col)
	if not DoesWindowNameExist(win) or not col then return end
	local r, g, b = col[1] or 240, col[2] or 240, col[3] or 240
	-- Guard against UOSA LabelSetTextColor same-color cache bug
	LabelSetTextColor(win, (r == 255) and 254 or (r + 1), g, b)
	LabelSetTextColor(win, r, g, b)
end

local function ResolveRootWindow(childWin)
	local cur = childWin
	for _ = 1, 6 do
		if not cur or cur == "" or cur == "Root" then break end
		if HuePickerWindow.ActiveWindows[cur] then
			return cur
		end
		cur = WindowGetParent(cur)
	end
	return nil
end

local function FormatHueStr(hueId)
	if HuesInfo and HuesInfo.FormatHue then
		return HuesInfo.FormatHue(hueId)
	end
	return string.format("Hue ID : %d", math.floor(tonumber(hueId) or 0))
end

----------------------------------------------------------------
-- Preview Display Update
----------------------------------------------------------------
function HuePickerWindow.UpdatePreview(win, hueId, customDesc)
	if not win or not DoesWindowNameExist(win) then return end
	local h = tonumber(hueId) or 0
	local r, g, b = GetHueRGB(h)
	local card = win .. "PreviewCard"
	if DoesWindowNameExist(card .. "Swatch") then
		WindowSetTintColor(card .. "Swatch", r, g, b)
	end
	local codeStr = FormatHueStr(h)
	if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
		codeStr = Artemis.UI.FitTextToWidth(codeStr, nil, 0.88, 272)
	end
	if DoesWindowNameExist(card .. "HueCode") then
		LabelSetText(card .. "HueCode", W(codeStr))
	end
	local descText = customDesc
	if not descText then
		local src = (HuesInfo and HuesInfo.GetSource) and HuesInfo.GetSource(h) or nil
		if src and src ~= "" then
			descText = string.format("RGB(%d, %d, %d) · %s（クリックで即染色）", r, g, b, src)
		elseif h == 0 then
			descText = string.format("RGB(%d, %d, %d) · 無色 / デフォルト色（クリックで染色）", r, g, b)
		else
			descText = string.format("RGB(%d, %d, %d) · パレット色（クリックで即染色）", r, g, b)
		end
	end
	if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
		descText = Artemis.UI.FitTextToWidth(descText, nil, 0.72, 272)
	end
	if DoesWindowNameExist(card .. "HueDesc") then
		LabelSetText(card .. "HueDesc", W(descText))
	end
end

----------------------------------------------------------------
-- Build 5-Step Brightness Buttons (Created Once Per Window)
----------------------------------------------------------------
local function BuildBrightnessButtons(win)
	local bar = win .. "BrightBar"
	if not DoesWindowNameExist(bar) then return end
	local btnW = 84
	local gap  = 5
	for i = 1, 5 do
		local step = HuePickerWindow.BRIGHTNESS_STEPS[i]
		local bName = bar .. "Btn" .. i
		if not DoesWindowNameExist(bName) then
			CreateWindowFromTemplate(bName, "ArtemisHueBrightBtnTemplate", bar)
			WindowClearAnchors(bName)
			WindowAddAnchor(bName, "topleft", bar, "topleft", (i - 1) * (btnW + gap), 0)
		end
		WindowSetId(bName, step.idx)
		if DoesWindowNameExist(bName .. "Label") then
			LabelSetText(bName .. "Label", W(step.label))
		end
	end
end

----------------------------------------------------------------
-- Build 200-Color Swatch Grid Pool (Created Once Per Window)
----------------------------------------------------------------
local function BuildSwatchPool(win)
	local frame = win .. "PaletteFrame"
	if not DoesWindowNameExist(frame) then return end
	local cols = HuePickerWindow.COLORS_PER_ROW
	local sz   = HuePickerWindow.SWATCH_SIZE
	local gap  = HuePickerWindow.SWATCH_GAP
	local padX = 20
	local padY = 6

	for idx = 1, HuePickerWindow.NUM_COLORS do
		local swName = frame .. "Sw" .. idx
		if not DoesWindowNameExist(swName) then
			CreateWindowFromTemplate(swName, "ArtemisHueSwatchTemplate", frame)
			local r = math.floor((idx - 1) / cols)
			local c = (idx - 1) % cols
			WindowClearAnchors(swName)
			WindowAddAnchor(swName, "topleft", frame, "topleft", padX + c * (sz + gap), padY + r * (sz + gap))
		end
		WindowSetShowing(swName .. "SelTop", false)
		WindowSetShowing(swName .. "SelBot", false)
		WindowSetShowing(swName .. "SelLeft", false)
		WindowSetShowing(swName .. "SelRight", false)
	end
end

----------------------------------------------------------------
-- Build 12 Curated Preset Chips (2 Columns x 6 Rows)
----------------------------------------------------------------
local function BuildPresetChips(win)
	local container = win .. "PresetContainer"
	if not DoesWindowNameExist(container) then return end
	local colW = 214
	local gapX = 12
	local rowH = 24
	local gapY = 4

	-- Note: 12 items = 6 rows x 2 cols -> 6*24 + 5*4 = 164? Wait, container is 106px?
	-- Adjust to compact 4 rows? No, let's adjust chip height to 16? No, 18px is readable!
	-- Let's make 12 items fit cleanly in 106px? Wait: 6 * 16 + 5 * 2 = 106 is tight for 11pt.
	-- Better: Resize PresetContainer dynamically or use 2 cols x 6 rows at 22px + 3px gap = 147px,
	-- and expand window height to 596px cleanly so zero clipping occurs!
	rowH = 22
	gapY = 3
	local totalH = 6 * rowH + 5 * gapY
	WindowSetDimensions(container, 440, totalH)
	WindowSetDimensions(win, 468, 404 + totalH + 48)
	if DoesWindowNameExist(win .. "BorderLeft") then
		WindowSetDimensions(win .. "BorderLeft", 2, 404 + totalH + 48)
	end
	if DoesWindowNameExist(win .. "BorderRight") then
		WindowSetDimensions(win .. "BorderRight", 2, 404 + totalH + 48)
	end
	local footerY = 404 + totalH + 8
	if DoesWindowNameExist(win .. "FooterLine") then
		WindowClearAnchors(win .. "FooterLine")
		WindowAddAnchor(win .. "FooterLine", "topleft", win, "topleft", 14, footerY)
	end
	if DoesWindowNameExist(win .. "FooterHint") then
		WindowClearAnchors(win .. "FooterHint")
		WindowAddAnchor(win .. "FooterHint", "topleft", win, "topleft", 14, footerY + 10)
	end
	if DoesWindowNameExist(win .. "ResetHueBtn") then
		WindowClearAnchors(win .. "ResetHueBtn")
		WindowAddAnchor(win .. "ResetHueBtn", "topright", win, "topright", -112, footerY + 6)
	end
	if DoesWindowNameExist(win .. "CancelBtn") then
		WindowClearAnchors(win .. "CancelBtn")
		WindowAddAnchor(win .. "CancelBtn", "topright", win, "topright", -14, footerY + 6)
	end

	for i = 1, #HuePickerWindow.PRESETS do
		local p = HuePickerWindow.PRESETS[i]
		local chip = container .. "Chip" .. i
		if not DoesWindowNameExist(chip) then
			CreateWindowFromTemplate(chip, "ArtemisHuePresetChipTemplate", container)
			WindowSetDimensions(chip, colW, rowH)
			local row = math.floor((i - 1) / 2)
			local col = (i - 1) % 2
			WindowClearAnchors(chip)
			WindowAddAnchor(chip, "topleft", container, "topleft", col * (colW + gapX), row * (rowH + gapY))
			if DoesWindowNameExist(chip .. "Accent") then
				WindowSetDimensions(chip .. "Accent", 3, rowH)
			end
		end
		WindowSetId(chip, p.hue)
		local r, g, b = GetHueRGB(p.hue)
		if DoesWindowNameExist(chip .. "Dot") then
			WindowSetTintColor(chip .. "Dot", r, g, b)
		end
		if DoesWindowNameExist(chip .. "Name") then
			LabelSetText(chip .. "Name", W(p.name))
		end
		if DoesWindowNameExist(chip .. "Code") then
			LabelSetText(chip .. "Code", W("#" .. tostring(p.hue)))
		end
		WindowSetShowing(chip .. "Accent", false)
	end
end

----------------------------------------------------------------
-- Apply Theme & Localization
----------------------------------------------------------------
function HuePickerWindow.ApplyTheme(win)
	if not win or not DoesWindowNameExist(win) then return end
	local inst = HuePickerWindow.ActiveWindows[win]
	local T = GetTheme()
	local isLight = (T.IsLightTheme == true)

	local bgCol     = T.WindowBG or (isLight and { 242, 235, 221 } or { 17, 22, 34 })
	local headCol   = T.HeaderBG or (isLight and { 226, 215, 195 } or { 13, 18, 28 })
	local panelCol  = T.PanelBG  or (isLight and { 234, 225, 208 } or { 23, 30, 46 })
	local btnCol    = T.BtnBG    or (isLight and { 222, 211, 190 } or { 28, 36, 54 })
	local borderCol = T.Border   or (isLight and { 170, 152, 124 } or { 58, 78, 118 })
	local accentCol = T.WindowAccent or { 77, 141, 255 }
	local txtMain   = T.TextPrimary   or (isLight and { 36, 30, 24 } or { 238, 243, 251 })
	local txtSub    = T.TextSecondary or (isLight and { 105, 92, 74 } or { 159, 176, 204 })

	Tint(win .. "BG", bgCol, 0.96)
	Tint(win .. "BorderTop", borderCol, 1.0)
	Tint(win .. "BorderBot", borderCol, 1.0)
	Tint(win .. "BorderLeft", borderCol, 1.0)
	Tint(win .. "BorderRight", borderCol, 1.0)
	Tint(win .. "HeaderBG", headCol, 1.0)
	Tint(win .. "HeaderDot", accentCol, 1.0)
	Tint(win .. "FooterLine", borderCol, 0.7)

	SetLabelColorSafe(win .. "Title", txtMain)
	SetLabelColorSafe(win .. "BrightLabel", txtSub)
	SetLabelColorSafe(win .. "BrightHint", txtSub)
	SetLabelColorSafe(win .. "PresetLabel", txtSub)
	SetLabelColorSafe(win .. "PresetHint", txtSub)
	SetLabelColorSafe(win .. "FooterHint", txtSub)

	-- Preview card
	local card = win .. "PreviewCard"
	Tint(card .. "BG", panelCol, 1.0)
	Tint(card .. "SwatchBorder", borderCol, 1.0)
	SetLabelColorSafe(card .. "HueCode", txtMain)
	SetLabelColorSafe(card .. "HueDesc", txtSub)

	-- Palette backdrop (keep dark neutral so colors pop clearly even in light theme)
	Tint(win .. "PaletteFrameBG", isLight and { 34, 30, 26 } or { 10, 13, 20 }, 1.0)

	-- Buttons
	local flatBtns = { win .. "CloseBtn", win .. "EyedropperBtn", win .. "ResetHueBtn", win .. "CancelBtn" }
	for i = 1, #flatBtns do
		local b = flatBtns[i]
		Tint(b .. "BG", btnCol, 1.0)
		SetLabelColorSafe(b .. "Label", txtMain)
	end
	Tint(win .. "EyedropperBtnAccent", accentCol, 1.0)

	-- Brightness buttons
	local curBright = (inst and inst.brightness) or 1
	local bar = win .. "BrightBar"
	local activeBg = isLight and { 205, 220, 245 } or { 34, 54, 92 }
	for i = 1, 5 do
		local bName = bar .. "Btn" .. i
		if DoesWindowNameExist(bName) then
			local isSel = (i == curBright)
			Tint(bName .. "BG", isSel and activeBg or btnCol, 1.0)
			if DoesWindowNameExist(bName .. "Accent") then
				Tint(bName .. "Accent", accentCol, 1.0)
				WindowSetShowing(bName .. "Accent", isSel)
			end
			if DoesWindowNameExist(bName .. "Label") then
				SetLabelColorSafe(bName .. "Label", isSel and (isLight and txtMain or { 255, 255, 255 }) or txtSub)
			end
		end
	end

	-- Preset chips
	local container = win .. "PresetContainer"
	for i = 1, #HuePickerWindow.PRESETS do
		local chip = container .. "Chip" .. i
		if DoesWindowNameExist(chip) then
			Tint(chip .. "BG", panelCol, 0.92)
			Tint(chip .. "Accent", accentCol, 1.0)
			Tint(chip .. "DotBorder", borderCol, 0.9)
			SetLabelColorSafe(chip .. "Name", txtMain)
			SetLabelColorSafe(chip .. "Code", txtSub)
		end
	end
end

function HuePickerWindow.RefreshLabels(win)
	if not win or not DoesWindowNameExist(win) then return end
	LabelSetText(win .. "Title", W("染め桶 カラーピッカー"))
	LabelSetText(win .. "CloseBtnLabel", W("×"))
	LabelSetText(win .. "EyedropperBtnLabel", W("スポイト"))
	LabelSetText(win .. "BrightLabel", W("明るさ（5段階）"))
	LabelSetText(win .. "BrightHint", W("クリックで200色パレットを一括切替"))
	LabelSetText(win .. "PresetLabel", W("定番プリセット（1クリック染色）"))
	LabelSetText(win .. "PresetHint", W("植物 / 顔料 / 特殊色"))
	LabelSetText(win .. "FooterHint", W("色クリックで即染色 ／ × でキャンセル"))
	LabelSetText(win .. "ResetHueBtnLabel", W("無色 (#0)"))
	LabelSetText(win .. "CancelBtnLabel", W("キャンセル"))

	local bar = win .. "BrightBar"
	for i = 1, 5 do
		local step = HuePickerWindow.BRIGHTNESS_STEPS[i]
		local lbl = bar .. "Btn" .. i .. "Label"
		if DoesWindowNameExist(lbl) then
			LabelSetText(lbl, W(step.label))
		end
	end
	local container = win .. "PresetContainer"
	for i = 1, #HuePickerWindow.PRESETS do
		local p = HuePickerWindow.PRESETS[i]
		local lbl = container .. "Chip" .. i .. "Name"
		if DoesWindowNameExist(lbl) then
			LabelSetText(lbl, W(p.name))
		end
	end
end

----------------------------------------------------------------
-- Differential Swatch Palette Update (Zero Window Create/Destroy)
----------------------------------------------------------------
function HuePickerWindow.UpdateHueTable(win, newBrightness)
	local inst = HuePickerWindow.ActiveWindows[win]
	if not inst then return end
	local b = math.max(1, math.min(5, math.floor(tonumber(newBrightness) or 1)))
	inst.brightness = b

	local frame = win .. "PaletteFrame"
	for i = 1, HuePickerWindow.NUM_COLORS do
		local hueId = ((i - 1) * 5) + b + 1
		local swName = frame .. "Sw" .. i
		if DoesWindowNameExist(swName) then
			WindowSetId(swName, hueId)
			local r, g, bCol = GetHueRGB(hueId)
			WindowSetTintColor(swName .. "Fill", r, g, bCol)
		end
	end

	HuePickerWindow.ApplyTheme(win)
	HuePickerWindow.UpdatePreview(win, ((1 - 1) * 5) + b + 1, "パレットにカーソルを合わせて色を確認")
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Shutdown / PickColor
----------------------------------------------------------------
function HuePickerWindow.Initialize()
	local win = SystemData.ActiveWindow.name
	local objId = (WindowData and WindowData.HuePicker and tonumber(WindowData.HuePicker.ObjectId)) or 0
	local listType = (WindowData and WindowData.HuePicker and tonumber(WindowData.HuePicker.ListType)) or 0

	if Interface and Interface.DestroyWindowOnClose then
		Interface.DestroyWindowOnClose[win] = true
	end

	WindowSetId(win, objId)
	HuePickerWindow[objId] = {
		ListType   = listType,
		Brightness = 1,
		WindowName = win,
	}
	HuePickerWindow.ActiveWindows[win] = {
		id         = objId,
		listType   = listType,
		brightness = 1,
		isPreview  = (HuePickerWindow._nextIsPreview == true),
	}
	HuePickerWindow.LastOpenedWin = win
	HuePickerWindow._nextIsPreview = false

	BuildBrightnessButtons(win)
	BuildSwatchPool(win)
	BuildPresetChips(win)
	HuePickerWindow.RefreshLabels(win)
	HuePickerWindow.UpdateHueTable(win, 1)
	HuePickerWindow.UpdatePreview(win, 341, "パレットまたはプリセットをクリックして染色")
end

function HuePickerWindow.Shutdown()
	local win = SystemData.ActiveWindow.name
	if HuePickerWindow.EyedropperWin == win then
		if DoesWindowNameExist(HuePickerWindow.LISTENER_WIN) then
			pcall(WindowUnregisterEventHandler, HuePickerWindow.LISTENER_WIN, SystemData.Events.TARGET_SEND_ID_CLIENT)
		end
		HuePickerWindow.EyedropperWin = nil
	end
	if HuePickerWindow.LastOpenedWin == win then
		HuePickerWindow.LastOpenedWin = nil
	end
	local inst = HuePickerWindow.ActiveWindows[win]
	if inst and inst.id then
		HuePickerWindow[inst.id] = nil
	end
	HuePickerWindow.ActiveWindows[win] = nil
end

function HuePickerWindow.PickColor(win, huePicked)
	local inst = HuePickerWindow.ActiveWindows[win]
	local h = math.floor(tonumber(huePicked) or 0)
	if inst and not inst.isPreview and type(HuePickerColorSelected) == "function" then
		pcall(HuePickerColorSelected, inst.id, inst.listType or 0, h)
	elseif inst and inst.isPreview then
		if WindowUtils and WindowUtils.ChatPrint then
			pcall(WindowUtils.ChatPrint, W(string.format("[HuePicker プレビュー] 選択色: %s", FormatHueStr(h))), SystemData.ChatLogFilters.SYSTEM)
		end
	end
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
end

----------------------------------------------------------------
-- UI Event Handlers
----------------------------------------------------------------
function HuePickerWindow.OnBrightnessClick()
	local btn = SystemData.ActiveWindow.name
	local win = ResolveRootWindow(btn)
	if not win then return end
	local stepIdx = WindowGetId(btn)
	HuePickerWindow.UpdateHueTable(win, stepIdx)
end

function HuePickerWindow.OnSwatchClick()
	local sw = SystemData.ActiveWindow.name
	local win = ResolveRootWindow(sw)
	if not win then return end
	local hueId = WindowGetId(sw)
	HuePickerWindow.PickColor(win, hueId)
end

function HuePickerWindow.OnSwatchMouseOver()
	local sw = SystemData.ActiveWindow.name
	local win = ResolveRootWindow(sw)
	if not win then return end
	local hueId = WindowGetId(sw)
	WindowSetShowing(sw .. "SelTop", true)
	WindowSetShowing(sw .. "SelBot", true)
	WindowSetShowing(sw .. "SelLeft", true)
	WindowSetShowing(sw .. "SelRight", true)
	HuePickerWindow.UpdatePreview(win, hueId)
end

function HuePickerWindow.OnSwatchMouseOverEnd()
	local sw = SystemData.ActiveWindow.name
	if not DoesWindowNameExist(sw) then return end
	WindowSetShowing(sw .. "SelTop", false)
	WindowSetShowing(sw .. "SelBot", false)
	WindowSetShowing(sw .. "SelLeft", false)
	WindowSetShowing(sw .. "SelRight", false)
end

function HuePickerWindow.OnPresetClick()
	local chip = SystemData.ActiveWindow.name
	local win = ResolveRootWindow(chip)
	if not win then return end
	local hueId = WindowGetId(chip)
	HuePickerWindow.PickColor(win, hueId)
end

function HuePickerWindow.OnPresetMouseOver()
	local chip = SystemData.ActiveWindow.name
	local win = ResolveRootWindow(chip)
	if not win then return end
	local T = GetTheme()
	local hueId = WindowGetId(chip)
	Tint(chip .. "BG", T.BtnHoverBG or { 44, 62, 96 }, 0.95)
	WindowSetShowing(chip .. "Accent", true)
	HuePickerWindow.UpdatePreview(win, hueId)
end

function HuePickerWindow.OnPresetMouseOverEnd()
	local chip = SystemData.ActiveWindow.name
	if not DoesWindowNameExist(chip) then return end
	local T = GetTheme()
	local isLight = (T.IsLightTheme == true)
	Tint(chip .. "BG", T.PanelBG or (isLight and { 234, 225, 208 } or { 23, 30, 46 }), 0.92)
	WindowSetShowing(chip .. "Accent", false)
end

function HuePickerWindow.OnResetHueClick()
	local win = ResolveRootWindow(SystemData.ActiveWindow.name)
	if not win then return end
	HuePickerWindow.PickColor(win, 0)
end

function HuePickerWindow.OnCloseClick()
	local win = ResolveRootWindow(SystemData.ActiveWindow.name)
	if win and DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
end

----------------------------------------------------------------
-- Eyedropper (In-World Item Hue Sampling)
----------------------------------------------------------------
local function EnsureEyedropperListener()
	local lWin = HuePickerWindow.LISTENER_WIN
	if not DoesWindowNameExist(lWin) then
		CreateWindowFromTemplate(lWin, "ArtemisCardTemplate", "Root")
		WindowSetDimensions(lWin, 1, 1)
		WindowSetAlpha(lWin, 0.0)
		if WindowSetHandleInput then
			pcall(WindowSetHandleInput, lWin, false)
		end
	end
	WindowSetShowing(lWin, true)
	return lWin
end

function HuePickerWindow.OnEyedropperClick()
	local win = ResolveRootWindow(SystemData.ActiveWindow.name) or HuePickerWindow.LastOpenedWin
	if not win or not DoesWindowNameExist(win) then return end
	if type(RequestTargetInfo) ~= "function" then
		HuePickerWindow.UpdatePreview(win, 0, "ターゲット取得APIが利用できません")
		return
	end

	local lWin = EnsureEyedropperListener()
	pcall(WindowUnregisterEventHandler, lWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
	HuePickerWindow.EyedropperWin = win

	if DoesWindowNameExist(win .. "EyedropperBtnLabel") then
		LabelSetText(win .. "EyedropperBtnLabel", W("対象指定中..."))
	end
	HuePickerWindow.UpdatePreview(win, 0, "スポイト待機中：装備・カバン内アイテムをクリック")

	pcall(WindowRegisterEventHandler, lWin, SystemData.Events.TARGET_SEND_ID_CLIENT, "HuePickerWindow.OnEyedropperTargetReceived")
	pcall(RequestTargetInfo)
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W("色を吸い取りたいアイテムをクリックしてください"), 1153, true)
	end
end

function HuePickerWindow.OnEyedropperTargetReceived()
	local lWin = HuePickerWindow.LISTENER_WIN
	if DoesWindowNameExist(lWin) then
		pcall(WindowUnregisterEventHandler, lWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	local win = HuePickerWindow.EyedropperWin or HuePickerWindow.LastOpenedWin
	HuePickerWindow.EyedropperWin = nil
	if not win or not DoesWindowNameExist(win) then return end

	if DoesWindowNameExist(win .. "EyedropperBtnLabel") then
		LabelSetText(win .. "EyedropperBtnLabel", W("スポイト"))
	end

	local objectId = (SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId)) or 0
	if objectId <= 0 then
		HuePickerWindow.UpdatePreview(win, 0, "スポイトをキャンセルしました")
		return
	end

	local tempReg = false
	if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[objectId] then
		RegisterWindowData(WindowData.ObjectInfo.Type, objectId)
		tempReg = true
	end
	local item = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId]
	local hueId = item and tonumber(item.hueId) or 0
	if tempReg then
		UnregisterWindowData(WindowData.ObjectInfo.Type, objectId)
	end

	local inst = HuePickerWindow.ActiveWindows[win]
	if hueId > 0 and hueId <= 999 then
		HuePickerWindow.UpdatePreview(win, hueId, "スポイト取得色 — 適用しました")
		if inst and inst.isPreview then
			if WindowUtils and WindowUtils.ChatPrint then
				pcall(WindowUtils.ChatPrint, W(string.format("[スポイト] %s を取得しました", FormatHueStr(hueId))), SystemData.ChatLogFilters.SYSTEM)
			end
		else
			HuePickerWindow.PickColor(win, hueId)
		end
	elseif hueId > 999 then
		HuePickerWindow.UpdatePreview(win, hueId, "通常染め桶の範囲外です（Hue #1〜999 のみ染色可）")
		if WindowUtils and WindowUtils.ChatPrint then
			pcall(WindowUtils.ChatPrint, W(string.format("[スポイト] %s は特殊色のため通常染め桶（#1〜999）では染色できません。", FormatHueStr(hueId))), SystemData.ChatLogFilters.SYSTEM)
		end
	else
		HuePickerWindow.UpdatePreview(win, 0, "無色（Hue #0）のアイテム、または色情報なし")
		if WindowUtils and WindowUtils.ChatPrint then
			pcall(WindowUtils.ChatPrint, W(string.format("[スポイト] 選択アイテムは無色（%s）または色情報を取得できませんでした。", FormatHueStr(0))), SystemData.ChatLogFilters.SYSTEM)
		end
	end
end

----------------------------------------------------------------
-- Tooltips & Global Refresh Hooks
----------------------------------------------------------------
function HuePickerWindow.OnButtonTooltip()
	local btn = SystemData.ActiveWindow.name
	if not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
	local tip = nil
	if string.find(btn, "EyedropperBtn", 1, true) then
		tip = "画面上の装備・アイテムをクリックしてその色（Hue #1〜999）を吸い取ります。"
	elseif string.find(btn, "ResetHueBtn", 1, true) then
		tip = "無色（Hue #0 / 元の色）を選択して染色します。"
	elseif string.find(btn, "CancelBtn", 1, true) or string.find(btn, "CloseBtn", 1, true) then
		tip = "染色せずにカラーピッカーを閉じます。"
	elseif string.find(btn, "BrightBarBtn", 1, true) then
		tip = "200色パレットの明度段階を切り替えます（1:最明 〜 5:最暗）。"
	end
	if tip then
		pcall(Tooltips.CreateTextOnlyTooltip, btn, W(tip))
	end
end

function HuePickerWindow.RefreshAllThemesAndLabels()
	for win, _ in pairs(HuePickerWindow.ActiveWindows) do
		if DoesWindowNameExist(win) then
			HuePickerWindow.RefreshLabels(win)
			HuePickerWindow.ApplyTheme(win)
		end
	end
end

function HuePickerWindow.OpenPreview()
	local win = "HuePickerWindow"
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	HuePickerWindow._nextIsPreview = true
	CreateWindow(win, true)
end

Artemis.HuePicker = HuePickerWindow
