----------------------------------------------------------------
-- Artemis Pooled Floating Damage Numbers
-- File: Modules/DamageWindow.lua
--
-- Overrides Source/DamageWindow.lua (preserved untouched as Default UI baseline).
-- Features:
--   1. Fixed 32-Slot Ring Pool (0 CreateWindow / 0 DestroyWindow in combat!)
--   2. Frame-rate independent delta-time (dt) upward float & smooth alpha fade
--   3. Per-mobile anti-overlap nudging (hitting Mob B never jumps Mob A's numbers)
--   4. Crisp outlined typography, "-N" incoming hit prefix & heavy-hit (>=50) pop
----------------------------------------------------------------

DamageWindow = {}

DamageWindow.POOL_SIZE      = 32
DamageWindow.DefaultAnchorY = 36
DamageWindow.ShiftYAmount   = 19
DamageWindow.OverlapRange   = 18
DamageWindow.FloatSpeed     = 76.0  -- pixels per second (dt-scaled)
DamageWindow.TotalLifetime  = 1.45  -- seconds
DamageWindow.FadeStartSec   = 1.00  -- seconds before smooth fade-out begins
DamageWindow.HeavyHitMin    = 50

DamageWindow.OTHERGETDAMAGE_COLOR = { r = 255, g = 232, b = 70  }
DamageWindow.HEAVY_DAMAGE_COLOR   = { r = 255, g = 162, b = 42  }
DamageWindow.YOUGETAMAGE_COLOR    = { r = 255, g = 74,  b = 74  }
DamageWindow.PETGETDAMAGE_COLOR   = { r = 246, g = 112, b = 255 }

DamageWindow.Enabled             = true
DamageWindow.PoolInitialized     = false
DamageWindow.FreeSlots           = {}
DamageWindow.ActiveSlots         = {}
DamageWindow.ActiveCount         = 0
DamageWindow.SpawnSeq            = 0
DamageWindow.AttachedId          = {} -- kept synced for legacy inspection
DamageWindow.AnchorY             = {}
DamageWindow.DamageArray         = {}
DamageWindow.LastDamaged         = 0
DamageWindow.waitSpecialDamage   = nil
DamageWindow.lastSpecialWaiting  = nil
DamageWindow.EventRegistered     = false

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then return Artemis.W(tostring(str or "")) end
	return StringToWString(tostring(str or ""))
end

local function EnsurePoolAllocated()
	if DamageWindow.PoolInitialized then
		return
	end
	DamageWindow.FreeSlots   = {}
	DamageWindow.ActiveSlots = {}
	DamageWindow.ActiveCount = 0
	for idx = DamageWindow.POOL_SIZE, 1, -1 do
		local winName = "DamageWindow" .. idx
		if not DoesWindowNameExist(winName) then
			pcall(CreateWindowFromTemplate, winName, "DamageWindow", "Root")
		end
		if DoesWindowNameExist(winName) then
			WindowSetShowing(winName, false)
			table.insert(DamageWindow.FreeSlots, idx)
		end
	end
	DamageWindow.PoolInitialized = true
end

local function ForceLabelColor(lbl, r, g, b)
	local dummyR = (r == 1) and 2 or 1
	LabelSetTextColor(lbl, dummyR, g, b)
	LabelSetTextColor(lbl, r, g, b)
end

local function ReleaseSlot(slotIdx)
	local slot = DamageWindow.ActiveSlots[slotIdx]
	if not slot then return end

	local winName = slot.winName
	if DoesWindowNameExist(winName) then
		if slot.isSelfRoot then
			if SelfHead and SelfHead.ClearWindowAnchorCache then
				SelfHead.ClearWindowAnchorCache(winName)
			end
			WindowClearAnchors(winName)
		elseif slot.mobileId and slot.mobileId ~= 0 then
			pcall(DetachWindowFromWorldObject, slot.mobileId, winName)
		end
	end
	if DoesWindowNameExist(winName) then
		-- [BUG-049] Restore font alpha before hiding so reused slots never enter WindowSetScale with stale ~0.0 alpha
		if slot.lblName and DoesWindowNameExist(slot.lblName) then
			WindowSetFontAlpha(slot.lblName, 1.0)
		end
		if slot.shdName and DoesWindowNameExist(slot.shdName) then
			WindowSetFontAlpha(slot.shdName, 0.92)
		end
		WindowSetShowing(winName, false)
	end

	DamageWindow.ActiveSlots[slotIdx] = nil
	DamageWindow.AttachedId[slotIdx]  = nil
	DamageWindow.AnchorY[slotIdx]     = nil
	DamageWindow.ActiveCount          = math.max(0, DamageWindow.ActiveCount - 1)
	table.insert(DamageWindow.FreeSlots, slotIdx)
end

local function AcquireSlot()
	EnsurePoolAllocated()
	local nFree = #DamageWindow.FreeSlots
	if nFree > 0 then
		local idx = DamageWindow.FreeSlots[nFree]
		DamageWindow.FreeSlots[nFree] = nil
		return idx
	end
	-- Pool saturated: recycle the oldest active slot in O(POOL_SIZE)
	local oldestIdx = 1
	local oldestSeq = math.huge
	for idx, slot in pairs(DamageWindow.ActiveSlots) do
		if slot.seq < oldestSeq then
			oldestSeq = slot.seq
			oldestIdx = idx
		end
	end
	ReleaseSlot(oldestIdx)
	local top = #DamageWindow.FreeSlots
	if top > 0 then
		local idx = DamageWindow.FreeSlots[top]
		DamageWindow.FreeSlots[top] = nil
		return idx
	end
	return 1
end

local function ShiftSameMobileSlotsUp(mobileId)
	local needsShift = false
	for _, slot in pairs(DamageWindow.ActiveSlots) do
		if slot.mobileId == mobileId and (DamageWindow.DefaultAnchorY - slot.anchorY) < DamageWindow.OverlapRange then
			needsShift = true
			break
		end
	end
	if not needsShift then
		return
	end
	for idx, slot in pairs(DamageWindow.ActiveSlots) do
		if slot.mobileId == mobileId then
			slot.anchorY = slot.anchorY - DamageWindow.ShiftYAmount
			DamageWindow.AnchorY[idx] = slot.anchorY
			if DoesWindowNameExist(slot.lblName) then
				WindowClearAnchors(slot.lblName)
				WindowAddAnchor(slot.lblName, "bottom", slot.winName, "bottom", 0, math.floor(slot.anchorY + 0.5))
			end
		end
	end
end

function DamageWindow.SetEnabled(enabled)
	DamageWindow.Enabled = (enabled == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_ShowDamageNumbers", DamageWindow.Enabled)
	end
	if not DamageWindow.Enabled then
		for idx, _ in pairs(DamageWindow.ActiveSlots) do
			ReleaseSlot(idx)
		end
	end
end

function DamageWindow.Initialize()
	if Interface and Interface.LoadBoolean then
		DamageWindow.Enabled = Interface.LoadBoolean("Artemis_ShowDamageNumbers", true)
	end
	EnsurePoolAllocated()
	if not DamageWindow.EventRegistered then
		WindowRegisterEventHandler("Root", SystemData.Events.DAMAGE_NUMBER_INIT, "DamageWindow.Init")
		DamageWindow.EventRegistered = true
	end
end

function DamageWindow.Shutdown()
	for idx, _ in pairs(DamageWindow.ActiveSlots) do
		ReleaseSlot(idx)
	end
end

local function SpawnFloatingEntry(mobileId, wtext, col, scaleMult)
	if not DamageWindow.Enabled or not mobileId or mobileId == 0 then
		return
	end

	ShiftSameMobileSlotsUp(mobileId)

	local slotIdx   = AcquireSlot()
	local winName   = "DamageWindow" .. slotIdx
	local lblName   = winName .. "Text"
	local shdName   = winName .. "Shadow"
	if not DoesWindowNameExist(winName) then return end

	local baseScale = (OverheadText and tonumber(OverheadText.OverhedTextSize)) or 1.0
	local finalScale = baseScale * (tonumber(scaleMult) or 1.0)

	DamageWindow.SpawnSeq = DamageWindow.SpawnSeq + 1
	local anchorY = DamageWindow.DefaultAnchorY

	-- [BUG-049] Step A: Restore font alpha before WindowSetScale so TextRenderer is never recreated with stale alpha
	if DoesWindowNameExist(lblName) then
		WindowSetFontAlpha(lblName, 1.0)
	end
	if DoesWindowNameExist(shdName) then
		WindowSetFontAlpha(shdName, 0.92)
	end

	-- Step B: Apply scale and attach (Self uses zoom-linked Artemis.SelfAnchor template; others keep world attach)
	WindowSetScale(winName, finalScale)
	local playerId   = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local isSelfRoot = (playerId > 0 and mobileId == playerId and SelfHead and SelfHead.IsValid and SelfHead.IsValid() and SelfHead.AnchorWindow ~= nil)
	local selfOffY   = 0
	if isSelfRoot then
		if DetachWindowFromWorldObject then
			pcall(DetachWindowFromWorldObject, mobileId, winName)
		end
		-- Cancel +DefaultAnchorY*finalScale and start 18px above hat top at every zoom level & text scale
		selfOffY = -(DamageWindow.DefaultAnchorY * finalScale) - 18.0
		SelfHead.AnchorWindow(winName, "head", 0, selfOffY, "bottom", true)
	else
		WindowClearAnchors(winName)
		AttachWindowToWorldObject(mobileId, winName)
	end

	-- Step C: Force-commit RGB color and nudge FontAlpha to flush C++ TextRenderer vertex buffer
	if DoesWindowNameExist(shdName) then
		ForceLabelColor(shdName, 0, 0, 0)
		LabelSetText(shdName, wtext)
		WindowSetFontAlpha(shdName, 0.91)
		WindowSetFontAlpha(shdName, 0.92)
	end
	if DoesWindowNameExist(lblName) then
		local r = (col and col.r) or 255
		local g = (col and col.g) or 232
		local b = (col and col.b) or 70
		ForceLabelColor(lblName, r, g, b)
		LabelSetText(lblName, wtext)
		WindowSetFontAlpha(lblName, 0.99)
		WindowSetFontAlpha(lblName, 1.0)
		WindowClearAnchors(lblName)
		WindowAddAnchor(lblName, "bottom", winName, "bottom", 0, anchorY)
	end

	-- Step D: Show window
	WindowSetShowing(winName, true)

	DamageWindow.ActiveSlots[slotIdx] = {
		seq        = DamageWindow.SpawnSeq,
		mobileId   = mobileId,
		winName    = winName,
		lblName    = lblName,
		shdName    = shdName,
		anchorY    = anchorY,
		elapsed    = 0,
		alpha      = 1.0,
		isSelfRoot = isSelfRoot,
		selfOffY   = selfOffY,
	}
	DamageWindow.AttachedId[slotIdx] = mobileId
	DamageWindow.AnchorY[slotIdx]    = anchorY
	DamageWindow.ActiveCount         = DamageWindow.ActiveCount + 1
end

function DamageWindow.Init()
	if not Damage or not Damage.mobileId then
		return
	end

	local mobileId = Damage.mobileId
	local amount   = tonumber(Damage.damageNumber) or 0
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0

	-- [BUG-641] Lightweight O(1) damage timestamp notification for HP-stall detection
	if MobileHealthBar and MobileHealthBar.OnMobileDamaged then
		MobileHealthBar.OnMobileDamaged(mobileId)
	end

	if DamageWindow.waitSpecialDamage then
		DamageWindow.AddText(mobileId, DamageWindow.waitSpecialDamage)
		DamageWindow.waitSpecialDamage  = nil
		DamageWindow.lastSpecialWaiting = nil
	end

	-- Combat state tracking
	if Interface then
		Interface.IsFighting         = true
		Interface.IsFightingLastTime = (tonumber(Interface.TimeSinceLogin) or 0) + 10
		Interface.CanLogout          = (tonumber(Interface.TimeSinceLogin) or 0) + 120
	end
	if PaperdollWindow then
		PaperdollWindow.GotDamage = true
	end

	local isPet = (MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobileId)) == true
	local color
	local scaleMult = 1.0
	local displayW

	if mobileId == playerId then
		color    = DamageWindow.YOUGETAMAGE_COLOR
		displayW = W("-" .. tostring(amount))
	elseif isPet then
		color    = DamageWindow.PETGETDAMAGE_COLOR
		displayW = W("-" .. tostring(amount))
	else
		-- BUG-578 (ML-15): Bound DamageArray to prevent unbounded session accumulation
		if DamageWindow.DamageArray[mobileId] == nil then
			DamageWindow._DamageArrayCount = (DamageWindow._DamageArrayCount or 0) + 1
			if DamageWindow._DamageArrayCount > 128 then
				local curTgt = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId) or 0
				local kept = 0
				for mid, _ in pairs(DamageWindow.DamageArray) do
					if mid ~= curTgt and mid ~= mobileId and (not IsMobile or not IsMobile(mid)) then
						DamageWindow.DamageArray[mid] = nil
					else
						kept = kept + 1
					end
				end
				if kept > 128 then
					DamageWindow.DamageArray = {}
					kept = 0
				end
				DamageWindow._DamageArrayCount = kept + 1
			end
		end
		DamageWindow.DamageArray[mobileId] = (DamageWindow.DamageArray[mobileId] or 0) + amount
		DamageWindow.LastDamaged           = mobileId
		if amount >= DamageWindow.HeavyHitMin then
			color     = DamageWindow.HEAVY_DAMAGE_COLOR
			scaleMult = 1.16
		else
			color     = DamageWindow.OTHERGETDAMAGE_COLOR
		end
		displayW = W(tostring(amount))
	end

	SpawnFloatingEntry(mobileId, displayW, color, scaleMult)
end

function DamageWindow.AddText(mobileId, text)
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	local col = (mobileId == playerId) and DamageWindow.YOUGETAMAGE_COLOR or DamageWindow.OTHERGETDAMAGE_COLOR
	SpawnFloatingEntry(mobileId, W(text), col, 1.0)
end

function DamageWindow.GetNextId()
	return AcquireSlot()
end

function DamageWindow.ShiftYWindowUp()
	if Damage and Damage.mobileId then
		ShiftSameMobileSlotsUp(Damage.mobileId)
	end
end

function DamageWindow.IsOverlap()
	return false
end

function DamageWindow.UpdateTime(timePassed)
	if DamageWindow.ActiveCount <= 0 then
		return
	end
	local dt = tonumber(timePassed) or 0
	if dt <= 0 then return end
	if dt > 0.12 then dt = 0.12 end

	local fadeSpan = math.max(0.1, DamageWindow.TotalLifetime - DamageWindow.FadeStartSec)

	for slotIdx, slot in pairs(DamageWindow.ActiveSlots) do
		slot.elapsed = slot.elapsed + dt
		if slot.elapsed >= DamageWindow.TotalLifetime then
			ReleaseSlot(slotIdx)
		else
			-- Keep self damage numbers locked to head across live zoom changes (diff-cached, 0 calls when static)
			if slot.isSelfRoot and SelfHead and SelfHead.IsValid and SelfHead.IsValid() then
				SelfHead.AnchorWindow(slot.winName, "head", 0, slot.selfOffY, "bottom", false)
			end
			slot.anchorY = slot.anchorY - (DamageWindow.FloatSpeed * dt)
			DamageWindow.AnchorY[slotIdx] = slot.anchorY

			if DoesWindowNameExist(slot.lblName) then
				-- [BUG-092] Re-anchor only when integer Y changes & quantize alpha to 0.04 steps (preserves BUG-049 color/scale safety)
				local intY = math.floor(slot.anchorY + 0.5)
				if slot.lastAnchorY ~= intY then
					slot.lastAnchorY = intY
					WindowClearAnchors(slot.lblName)
					WindowAddAnchor(slot.lblName, "bottom", slot.winName, "bottom", 0, intY)
				end

				if slot.elapsed > DamageWindow.FadeStartSec then
					local alpha = math.max(0.0, 1.0 - ((slot.elapsed - DamageWindow.FadeStartSec) / fadeSpan))
					local alphaStep = math.floor(alpha * 25 + 0.5)
					if slot.lastAlphaStep ~= alphaStep then
						slot.lastAlphaStep = alphaStep
						local qAlpha = alphaStep / 25.0
						WindowSetFontAlpha(slot.lblName, qAlpha)
						if DoesWindowNameExist(slot.shdName) then
							WindowSetFontAlpha(slot.shdName, qAlpha * 0.92)
						end
					end
				end
			else
				ReleaseSlot(slotIdx)
			end
		end
	end

	if DamageWindow.ActiveCount == 0 and Damage then
		Damage.numWindow = 0
	end
end
