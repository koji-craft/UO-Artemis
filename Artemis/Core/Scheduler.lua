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
Sched.CurrentFPS    = 60
Sched.AvgFrameMs    = 16.7

Sched.FrameTasks = Sched.FrameTasks or {}
Sched.FastTasks  = Sched.FastTasks  or {}
Sched.SlowTasks  = Sched.SlowTasks  or {}
Sched.SecTasks   = Sched.SecTasks   or {}

----------------------------------------------------------------
-- Task Registration API
-- tier = "frame" (0ms) | "fast" (50ms) | "slow" (500ms) | "1s" (1000ms)
----------------------------------------------------------------
function Sched.Register(name, tier, callback)
	if not name or type(callback) ~= "function" then
		return
	end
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

----------------------------------------------------------------
-- Main Update Loop (Called from Interface.Update)
----------------------------------------------------------------
function Sched.Update(timePassed)
	local dt = tonumber(timePassed) or 0
	if dt < 0 then dt = 0 end
	if dt > 0.5 then dt = 0.5 end

	Sched.TotalTime    = Sched.TotalTime + dt
	Sched.FastAccum    = Sched.FastAccum + dt
	Sched.SlowAccum    = Sched.SlowAccum + dt
	Sched.SecAccum     = (Sched.SecAccum or 0) + dt
	Sched.MetricsAccum = Sched.MetricsAccum + dt
	Sched.FrameCounter = Sched.FrameCounter + 1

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
		Sched.FrameCounter = 0
		Sched.MetricsAccum = 0
	end

	-- 2. Execute Immediate Frame Tasks (0ms: RG Gate & Cursor Target)
	for name, task in pairs(Sched.FrameTasks) do
		Artemis.SafeCall("Frame:" .. name, task.fn, dt, Sched.TotalTime)
	end

	-- 3. Execute Fast Tasks (50ms: Combat HUD & Gauges)
	if Sched.FastAccum >= fastInterval then
		local elapsed = Sched.FastAccum
		Sched.FastAccum = 0
		for name, task in pairs(Sched.FastTasks) do
			Artemis.SafeCall("Fast:" .. name, task.fn, elapsed, Sched.TotalTime)
		end
	end

	-- 4. Execute Slow Tasks (500ms: Memory GC & Diagnostics)
	if Sched.SlowAccum >= slowInterval then
		local elapsed = Sched.SlowAccum
		Sched.SlowAccum = 0
		for name, task in pairs(Sched.SlowTasks) do
			Artemis.SafeCall("Slow:" .. name, task.fn, elapsed, Sched.TotalTime)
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
			Artemis.SafeCall("1s:" .. name, task.fn, elapsed, Sched.TotalTime)
		end
	end
end
