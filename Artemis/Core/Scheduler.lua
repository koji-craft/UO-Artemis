----------------------------------------------------------------
-- Artemis Priority Tick Scheduler & Performance Monitor
-- File: Core/Scheduler.lua
--
-- Replaces scattered per-window OnUpdate handlers with a single,
-- deterministic 3-tier loop:
--   1. FrameTick (0ms) : Target cursor release, RG gate trigger
--   2. FastTick (50ms) : HUD gauges, overhead bars, range radar
--   3. SlowTick (500ms): Memory GC, buff cleanup, diagnostics
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Scheduler = Artemis.Scheduler or {}

local Sched = Artemis.Scheduler
Sched.TotalTime     = 0
Sched.FastAccum     = 0
Sched.SlowAccum     = 0
Sched.MetricsAccum  = 0
Sched.FrameCounter  = 0
Sched.CurrentFPS        = 60
Sched.AvgFrameMs        = 16.7
Sched.SmoothedFrameMs   = 16.7
Sched.MaxFrameMs        = 16.7
Sched._WindowMaxFrameMs = 0

Sched.FrameTasks = Sched.FrameTasks or {}
Sched.FastTasks  = Sched.FastTasks  or {}
Sched.SlowTasks  = Sched.SlowTasks  or {}
Sched.SecTasks   = Sched.SecTasks   or {}
Sched.Timers     = Sched.Timers     or {}
Sched._NextTimerId = tonumber(Sched._NextTimerId) or 0
Sched.IsShuttingDown = false

----------------------------------------------------------------
-- Task Registration API
-- tier = "frame" (0ms) | "fast" (50ms) | "slow" (500ms) | "1s" (1000ms)
----------------------------------------------------------------
function Sched.Register(name, tier, callback)
	if not name or type(callback) ~= "function" then
		return
	end
	Sched.IsShuttingDown = false
	local entry = { name = name, fn = callback }
	if tier == "frame" then
		Sched.FrameTasks[name] = entry
	elseif tier == "slow" then
		Sched.SlowTasks[name] = entry
	elseif tier == "1s" then
		Sched.SecTasks[name] = entry
	else
		Sched.FastTasks[name] = entry
	end
end

function Sched.Unregister(name)
	if not name then return end
	Sched.FrameTasks[name] = nil
	Sched.FastTasks[name]  = nil
	Sched.SlowTasks[name]  = nil
	Sched.SecTasks[name]   = nil
end

-- [BUG-463] One-shot delayed timer API (returns timer id; cancellable via Sched.CancelAfter)
function Sched.After(delaySec, callback)
	if type(callback) ~= "function" then
		return nil
	end
	Sched.IsShuttingDown = false
	local delay = math.max(0, tonumber(delaySec) or 0)
	local runAt = (tonumber(Sched.TotalTime) or 0) + delay
	Sched._NextTimerId = (tonumber(Sched._NextTimerId) or 0) + 1
	local id = Sched._NextTimerId
	Sched.Timers = Sched.Timers or {}
	Sched.Timers[id] = { id = id, runAt = runAt, fn = callback }
	return id
end

function Sched.CancelAfter(id)
	if id ~= nil and Sched.Timers then
		Sched.Timers[id] = nil
	end
end

function Sched.Shutdown()
	Sched.IsShuttingDown = true
	Sched.FrameTasks = {}
	Sched.FastTasks  = {}
	Sched.SlowTasks  = {}
	Sched.SecTasks   = {}
	Sched.Timers     = {}
end

----------------------------------------------------------------
-- Main Update Loop (Called from Interface.Update)
----------------------------------------------------------------
function Sched.Update(timePassed)
	if Sched.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	local dt = tonumber(timePassed) or 0
	if dt < 0 then dt = 0 end
	if dt > 0.5 then dt = 0.5 end

	Sched.TotalTime    = Sched.TotalTime + dt

	-- 0. [BUG-463] Execute one-shot delayed timers (0ms skip when empty; collect-then-run for re-entrancy safety)
	if Sched.Timers and next(Sched.Timers) ~= nil then
		local due = nil
		for id, t in pairs(Sched.Timers) do
			if t and Sched.TotalTime >= (tonumber(t.runAt) or 0) then
				due = due or {}
				due[#due + 1] = t
				Sched.Timers[id] = nil
			end
		end
		if due then
			for i = 1, #due do
				if Sched.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
					break
				end
				local t = due[i]
				Artemis.SafeCall("After:" .. tostring(t.id), t.fn)
			end
		end
	end

	Sched.FastAccum    = Sched.FastAccum + dt
	Sched.SlowAccum    = Sched.SlowAccum + dt
	Sched.SecAccum     = (Sched.SecAccum or 0) + dt
	Sched.MetricsAccum = Sched.MetricsAccum + dt
	Sched.FrameCounter = Sched.FrameCounter + 1

	-- BUG-018: Sample true per-frame time every frame (eliminates FastTick strobe aliasing)
	if dt > 0 then
		local frameMs = dt * 1000.0
		Sched.SmoothedFrameMs = ((Sched.SmoothedFrameMs or 16.7) * 0.90) + (frameMs * 0.10)
		if frameMs > (Sched._WindowMaxFrameMs or 0) then
			Sched._WindowMaxFrameMs = frameMs
		end
	end

	local cfg = (Artemis.Config and Artemis.Config.Scheduler) or {}
	local fastInterval = cfg.FastTickInterval or 0.05
	local slowInterval = cfg.SlowTickInterval or 0.50
	local metricsWin   = cfg.MetricsWindowSec or 1.00

	-- 1. Update FPS & Frame Time Metrics
	if Sched.MetricsAccum >= metricsWin then
		Sched.CurrentFPS = math.floor((Sched.FrameCounter / Sched.MetricsAccum) + 0.5)
		if Sched.FrameCounter > 0 then
			Sched.AvgFrameMs = (Sched.MetricsAccum / Sched.FrameCounter) * 1000.0
		end
		if (Sched._WindowMaxFrameMs or 0) > 0 then
			Sched.MaxFrameMs = Sched._WindowMaxFrameMs
		end
		Sched._WindowMaxFrameMs = 0
		Sched.FrameCounter      = 0
		Sched.MetricsAccum      = 0
	end

	-- BUG-596: Zero-cost opt-in crash probe trace (only active when GenericGump.DEBUG_CRASH_PROBE == true)
	local probeTrace = (GenericGump and GenericGump.DEBUG_CRASH_PROBE == true and GenericGump.ShouldTraceScheduler and GenericGump.ShouldTraceScheduler()) == true

	-- 2. Execute Immediate Frame Tasks (0ms: RG Gate & Cursor Target)
	for name, task in pairs(Sched.FrameTasks) do
		if probeTrace then GenericGump.ProbeLog("SCHED_PRE", 0, name, "tier=frame") end
		Artemis.SafeCall("Frame:" .. name, task.fn, dt, Sched.TotalTime)
		if probeTrace then GenericGump.ProbeLog("SCHED_POST", 0, name, "tier=frame") end
	end

	-- 3. Execute Fast Tasks (50ms: Combat HUD & Gauges)
	if Sched.FastAccum >= fastInterval then
		local elapsed = Sched.FastAccum
		Sched.FastAccum = 0
		for name, task in pairs(Sched.FastTasks) do
			if probeTrace then GenericGump.ProbeLog("SCHED_PRE", 0, name, "tier=fast") end
			Artemis.SafeCall("Fast:" .. name, task.fn, elapsed, Sched.TotalTime)
			if probeTrace then GenericGump.ProbeLog("SCHED_POST", 0, name, "tier=fast") end
		end
	end

	-- 4. Execute Slow Tasks (500ms: Memory GC & Diagnostics)
	if Sched.SlowAccum >= slowInterval then
		local elapsed = Sched.SlowAccum
		Sched.SlowAccum = 0
		for name, task in pairs(Sched.SlowTasks) do
			if probeTrace then GenericGump.ProbeLog("SCHED_PRE", 0, name, "tier=slow") end
			Artemis.SafeCall("Slow:" .. name, task.fn, elapsed, Sched.TotalTime)
			if probeTrace then GenericGump.ProbeLog("SCHED_POST", 0, name, "tier=slow") end
		end
	end

	-- 5. Execute 1-Second Tasks (1000ms: Buff/Debuff Countdown)
	if Sched.SecTasks and Sched.SecAccum >= 1.0 then
		local elapsed = Sched.SecAccum
		Sched.SecAccum = Sched.SecAccum - 1.0
		if Sched.SecAccum >= 1.0 then
			Sched.SecAccum = 0
		end
		for name, task in pairs(Sched.SecTasks) do
			if probeTrace then GenericGump.ProbeLog("SCHED_PRE", 0, name, "tier=1s") end
			Artemis.SafeCall("1s:" .. name, task.fn, elapsed, Sched.TotalTime)
			if probeTrace then GenericGump.ProbeLog("SCHED_POST", 0, name, "tier=1s") end
		end
	end
end
