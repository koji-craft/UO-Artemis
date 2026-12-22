----------------------------------------------------------------
-- Artemis Configuration & Combat Tuning Parameters
-- File: Config/CombatTuning.lua
--
-- All combat timings, thresholds, memory GC intervals, and
-- modern dark-HUD theme colors are centralized in this single
-- file for effortless adjustment and AI tuning.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.Config = {
	----------------------------------------------------------------
	-- 1. Tick Scheduler Intervals (Seconds)
	----------------------------------------------------------------
	Scheduler = {
		FastTickInterval = 0.05,  -- 50ms  (20 Hz): HUD bars, target range checks
		SlowTickInterval = 0.50,  -- 500ms (2 Hz) : Memory GC, buff cleanup, metrics
		MetricsWindowSec = 1.00,  -- 1.0s         : FPS / frame-time averaging window
	},

	----------------------------------------------------------------
	-- 2. Memory & WindowData Garbage Collection (32-bit 2GB Protection)
	----------------------------------------------------------------
	Memory = {
		EnableAutoGC         = true,
		MobileStatusTTL      = 30.0,  -- Unregister off-screen MobileStatus after 30s
		MobileNameTTL        = 45.0,  -- Unregister unused MobileName after 45s
		ObjectInfoTTL        = 25.0,  -- Unregister unused ObjectInfo after 25s
		MaxCachedMobiles     = 60,    -- Hard cap on tracked mobiles
		MaxDebugLogEntries   = 80,    -- Ring buffer cap for in-game Debug Console
	},

	----------------------------------------------------------------
	-- 3. Combat & Reserve Gate (RG) Timing Parameters
	----------------------------------------------------------------
	Combat = {
		GateHoldSeconds      = 60.0,  -- Initial TYPE_DELAY gate hold duration
		GateReleaseSeconds   = 0.01,  -- Shortened delay to trigger next C++ macro step
		DefaultSpellDelay    = 1.95,  -- Default delay between 1st spell release and 2nd spell
		FastFollowUpDelay    = 0.35,  -- Delay before Bushido Counter Attack / fast follow-up
		RecoveryRetryDelay   = 0.25,  -- Retry interval when textId 502644 (not recovered) occurs
		MaxSpellRange        = 10,    -- Standard spell target range (tiles)
		LongRangeAtlas       = 12,    -- Extended range for area / special checks
		LowHPWarningPercent  = 40,    -- HP % threshold for visual warning tint
		CriticalHPPercent    = 25,    -- HP % threshold for critical alert
	},

	----------------------------------------------------------------
	-- 4. Modern Dark-Mode HUD Theme Palette (RGB + Alpha)
	----------------------------------------------------------------
	Theme = {
		-- Window surfaces
		WindowBG       = { r = 16,  g = 20,  b = 28,  a = 0.90 },
		WindowBorder   = { r = 52,  g = 68,  b = 92,  a = 0.95 },
		WindowAccent   = { r = 56,  g = 189, b = 248, a = 1.00 }, -- Artemis Cyan
		CardBG         = { r = 24,  g = 30,  b = 42,  a = 0.88 },
		CardBorder     = { r = 40,  g = 52,  b = 72,  a = 0.90 },

		-- Interactive buttons
		BtnNormalBG     = { r = 28,  g = 38,  b = 54,  a = 0.92 },
		BtnNormalBorder = { r = 58,  g = 78,  b = 108, a = 0.95 },
		BtnHoverBG      = { r = 42,  g = 64,  b = 96,  a = 0.98 },
		BtnHoverBorder  = { r = 88,  g = 196, b = 255, a = 1.00 },

		-- Semantic button styles
		BtnPrimaryBG     = { r = 18,  g = 92,  b = 138, a = 0.95 },
		BtnPrimaryBorder = { r = 56,  g = 189, b = 248, a = 1.00 },
		BtnSuccessBG     = { r = 16,  g = 96,  b = 68,  a = 0.95 },
		BtnSuccessBorder = { r = 52,  g = 211, b = 153, a = 1.00 },
		BtnWarningBG     = { r = 120, g = 68,  b = 16,  a = 0.95 },
		BtnWarningBorder = { r = 251, g = 191, b = 36,  a = 1.00 },
		BtnDangerBG      = { r = 124, g = 28,  b = 38,  a = 0.95 },
		BtnDangerBorder  = { r = 248, g = 113, b = 113, a = 1.00 },

		-- Status Gauge Bars (Matched to Default UI HealthBarColor & PartyBars)
		GaugeBG        = { r = 10,  g = 14,  b = 20,  a = 0.92 },
		GaugeBorder    = { r = 38,  g = 48,  b = 66,  a = 0.95 },
		HPNormal       = { r = 255, g = 0,   b = 0,   a = 0.95 }, -- Default UI Red
		HPPoisoned     = { r = 0,   g = 255, b = 0,   a = 0.95 }, -- Default UI Poison Green
		HPYellow       = { r = 255, g = 255, b = 0,   a = 0.95 }, -- Default UI Invul / Cursed Yellow
		HPLow          = { r = 255, g = 0,   b = 0,   a = 0.95 }, -- Default UI Red
		ManaBar        = { r = 0,   g = 124, b = 246, a = 0.95 }, -- Default UI Mana Blue
		StamBar        = { r = 255, g = 255, b = 0,   a = 0.95 }, -- Default UI Stamina Yellow

		-- Typography
		TextPrimary    = { r = 241, g = 245, b = 249 },
		TextSecondary  = { r = 148, g = 163, b = 184 },
		TextAccent     = { r = 56,  g = 189, b = 248 },
		TextSuccess    = { r = 74,  g = 222, b = 128 },
		TextWarning    = { r = 251, g = 191, b = 36  },
		TextDanger     = { r = 248, g = 113, b = 113 },
	},
}
