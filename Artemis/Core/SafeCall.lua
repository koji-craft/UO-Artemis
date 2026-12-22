----------------------------------------------------------------
-- Artemis Error Trap, SafeCall & In-Game Debug Console
-- File: Core/SafeCall.lua
--
-- Protects every lifecycle hook and button callback with pcall.
-- Displays real-time errors, logs, and WindowData inspections
-- inside the built-in "Artemis Debug Console" window.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Debug = Artemis.Debug or {}

local Dbg = Artemis.Debug
Dbg.Logs = Dbg.Logs or {}
Dbg.ErrorCount = Dbg.ErrorCount or 0
Dbg.WindowName = "ArtemisDebugConsole"
Dbg.VisibleLines = 14

----------------------------------------------------------------
-- 1. SafeCall Wrapper (Prevents silent Lua halts)
----------------------------------------------------------------
function Artemis.SafeCall(tag, fn, ...)
	if type(fn) ~= "function" then
		return false, "Not a function"
	end
	local ok, res = pcall(fn, ...)
	if not ok then
		Dbg.ErrorCount = Dbg.ErrorCount + 1
		local rawErr = tostring(res or "")
		rawErr = string.gsub(rawErr, '%[string "UserInterface/[^/]+/([^"]+)"%]:', "%1:")
		rawErr = string.gsub(rawErr, '%[string "([^"]+)"%]:', "%1:")
		local errMsg = string.format("[ERR #%d] (%s): %s", Dbg.ErrorCount, tostring(tag), rawErr)
		Dbg.PushLog("ERROR", errMsg)
		if Debug and Debug.Print then
			pcall(Debug.Print, Artemis.W(errMsg))
		end
		-- Auto-highlight console button on error
		if Artemis.ControlBar and Artemis.ControlBar.OnErrorLogged then
			pcall(Artemis.ControlBar.OnErrorLogged, Dbg.ErrorCount)
		end
	end
	return ok, res
end

----------------------------------------------------------------
-- 1B. BUG-045: Generic Extension Registry (Kernel Layer so ProModules/* can register before Boot.lua)
----------------------------------------------------------------
Artemis.Extensions = Artemis.Extensions or {}
Artemis.Extensions._Registry = Artemis.Extensions._Registry or {}
Artemis.Extensions._Order    = Artemis.Extensions._Order or {}

function Artemis.Extensions.Register(name, handlers)
	if type(name) ~= "string" or name == "" or type(handlers) ~= "table" then return end
	if not Artemis.Extensions._Registry[name] then
		table.insert(Artemis.Extensions._Order, name)
	end
	Artemis.Extensions._Registry[name] = handlers
end

function Artemis.Extensions.RunHook(hookName, ...)
	for _, name in ipairs(Artemis.Extensions._Order) do
		local h = Artemis.Extensions._Registry[name]
		local fn = h and h[hookName]
		if type(fn) == "function" then
			Artemis.SafeCall("Ext:" .. name .. "." .. hookName, fn, ...)
		end
	end
end

----------------------------------------------------------------
-- 2. Logging Ring Buffer
----------------------------------------------------------------
function Dbg.PushLog(level, message)
	local maxEntries = (Artemis.Config and Artemis.Config.Memory and Artemis.Config.Memory.MaxDebugLogEntries) or 80
	local entry = {
		level = level or "INFO",
		text  = Artemis.S(message),
		Index = #Dbg.Logs + 1,
	}
	table.insert(Dbg.Logs, entry)
	while #Dbg.Logs > maxEntries do
		table.remove(Dbg.Logs, 1)
	end
	if DoesWindowNameExist(Dbg.WindowName) and WindowGetShowing(Dbg.WindowName) then
		Dbg.RefreshView()
	end
end

function Artemis.Log(msg)
	Dbg.PushLog("INFO", msg)
end

function Artemis.Warn(msg)
	Dbg.PushLog("WARN", msg)
end

function Artemis.Error(msg)
	Dbg.ErrorCount = Dbg.ErrorCount + 1
	Dbg.PushLog("ERROR", msg)
end

----------------------------------------------------------------
-- 3. In-Game Debug Console UI (100% Built via UIBuilder!)
----------------------------------------------------------------
function Dbg.CreateConsoleWindow()
	if DoesWindowNameExist(Dbg.WindowName) then
		return
	end
	local UI = Artemis.UI
	local theme = Artemis.Config.Theme
	local win = Dbg.WindowName

	UI.CreateWindow({
		name      = win,
		width     = 680,
		height    = 410,
		point     = "center",
		x         = 0,
		y         = 40,
		visible   = false,
		movable   = true,
		savePos   = true,
	})

	-- Header Title & Buttons
	UI.CreateLabel(win, win .. "Title", {
		text  = "ARTEMIS DEBUG CONSOLE & LIVE INSPECTOR",
		x     = 14,
		y     = 10,
		width = 420,
		color = theme.TextAccent,
	})

	UI.CreateButton(win, win .. "BtnInspect", {
		text    = "状態診断",
		x       = 456,
		y       = 7,
		width   = 90,
		height  = 24,
		style   = "primary",
		tooltip = "現在のメモリ・WindowData登録数・プレイヤー座標を出力します",
		onClick = function() Dbg.DumpSystemStatus() end,
	})

	UI.CreateButton(win, win .. "BtnClear", {
		text    = "クリア",
		x       = 552,
		y       = 7,
		width   = 80,
		height  = 24,
		style   = "default",
		onClick = function()
			Dbg.Logs = {}
			Dbg.ErrorCount = 0
			Dbg.RefreshView()
			if Artemis.ControlBar and Artemis.ControlBar.OnErrorLogged then
				Artemis.ControlBar.OnErrorLogged(0)
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = 642,
		y       = 7,
		width   = 26,
		height  = 24,
		style   = "danger",
		tooltip = "デバッグコンソールを閉じます",
		onClick = function() WindowSetShowing(win, false) end,
	})

	-- Log Output Card
	local card = UI.CreateCard(win, win .. "LogCard", {
		x      = 12,
		y      = 38,
		width  = 656,
		height = 318,
		bg     = { r = 10, g = 13, b = 18, a = 0.95 },
	})

	for i = 1, Dbg.VisibleLines do
		UI.CreateLabel(card, win .. "Line" .. i, {
			text   = "",
			x      = 8,
			y      = 6 + (i - 1) * 22,
			width  = 640,
			height = 20,
			color  = theme.TextPrimary,
		})
	end

	-- Live Lua Command Runner Bar at bottom
	UI.CreateLabel(win, win .. "CmdPrompt", {
		text  = "Lua >",
		x     = 14,
		y     = 368,
		width = 50,
		color = theme.TextAccent,
	})

	UI.CreateEditBox(win, win .. "CmdBox", {
		x       = 64,
		y       = 364,
		width   = 512,
		height  = 28,
		onEnter = function(wtext)
			Dbg.ExecuteLuaSnippet(Artemis.S(wtext))
			UI.SetEditBoxText(win .. "CmdBox", "")
		end,
	})

	UI.CreateButton(win, win .. "BtnRunCmd", {
		text    = "▶ 実行",
		x       = 584,
		y       = 364,
		width   = 84,
		height  = 28,
		style   = "success",
		onClick = function()
			local wtext = UI.GetEditBoxText(win .. "CmdBox")
			Dbg.ExecuteLuaSnippet(Artemis.S(wtext))
			UI.SetEditBoxText(win .. "CmdBox", "")
		end,
	})

	Dbg.RefreshView()
end

function Dbg.RefreshView()
	local win = Dbg.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local theme = Artemis.Config.Theme
	local total = #Dbg.Logs
	local startIdx = math.max(1, total - Dbg.VisibleLines + 1)

	for lineIdx = 1, Dbg.VisibleLines do
		local logEntry = Dbg.Logs[startIdx + lineIdx - 1]
		local lbl = win .. "Line" .. lineIdx
		if logEntry then
			local col = { r = 226, g = 232, b = 240 }
			if logEntry.level == "ERROR" then
				col = { r = 248, g = 113, b = 113 }
			elseif logEntry.level == "WARN" then
				col = { r = 251, g = 191, b = 36 }
			elseif logEntry.level == "CMD" then
				col = { r = 56, g = 189, b = 248 }
			elseif logEntry.level == "OK" then
				col = { r = 74, g = 222, b = 128 }
			end
			Artemis.UI.SetText(lbl, string.format("[%02d] %s", logEntry.Index, logEntry.text), col)
		else
			Artemis.UI.SetText(lbl, "", { r = 148, g = 163, b = 184 })
		end
	end
end

function Dbg.ToggleConsole()
	if not DoesWindowNameExist(Dbg.WindowName) then
		Dbg.CreateConsoleWindow()
	end
	local showing = WindowGetShowing(Dbg.WindowName)
	WindowSetShowing(Dbg.WindowName, not showing)
	if not showing then
		Dbg.RefreshView()
	end
end

function Dbg.ExecuteLuaSnippet(codeStr)
	if not codeStr or codeStr == "" then
		return
	end
	Dbg.PushLog("CMD", "> " .. codeStr)
	if not loadstring then
		Dbg.PushLog("WARN", "loadstring is unavailable in this environment.")
		return
	end
	local fn, compileErr = loadstring(codeStr)
	if not fn then
		Dbg.PushLog("ERROR", "Syntax Error: " .. tostring(compileErr))
		return
	end
	local ok, result = pcall(fn)
	if not ok then
		Dbg.PushLog("ERROR", "Runtime Error: " .. tostring(result))
	else
		Dbg.PushLog("OK", "=> " .. tostring(result))
	end
end

function Dbg.DumpSystemStatus()
	local stats = Artemis.DataStore and Artemis.DataStore.GetDiagnostics() or {}
	local pId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	local px = (WindowData and WindowData.PlayerLocation and WindowData.PlayerLocation.x) or 0
	local py = (WindowData and WindowData.PlayerLocation and WindowData.PlayerLocation.y) or 0
	local facet = (WindowData and WindowData.PlayerLocation and WindowData.PlayerLocation.facet) or 0
	local fps = (Artemis.Scheduler and Artemis.Scheduler.CurrentFPS) or 0

	Dbg.PushLog("OK", string.format(
		"=== Artemis v%s Diagnostics | FPS: %d | PlayerID: %d Pos:(%d,%d F:%d) ===",
		tostring(Artemis.Version), fps, pId, px, py, facet
	))
	Dbg.PushLog("INFO", string.format(
		"WindowData Counts -> Status:%d | Names:%d | Objects:%d | Props:%d | ManagedGC:%d",
		stats.mobileStatus or 0,
		stats.mobileNames or 0,
		stats.objectInfo or 0,
		stats.itemProps or 0,
		stats.managedCount or 0
	))
end
