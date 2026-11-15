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

local function ReleaseSlot(slotIdx)
	local slot = DamageWindow.ActiveSlots[slotIdx]
	if not slot then return end

	local winName = slot.winName
	if slot.mobileId and slot.mobileId ~= 0 and DoesWindowNameExist(winName) then
		pcall(DetachWindowFromWorldObject, slot.mobileId, winName)
	end
	if DoesWindowNameExist(winName) then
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

	WindowSetScale(winName, finalScale)
	AttachWindowToWorldObject(mobileId, winName)

	if DoesWindowNameExist(shdName) then
		LabelSetText(shdName, wtext)
		LabelSetTextColor(shdName, 0, 0, 0)
		WindowSetFontAlpha(shdName, 0.92)
	end
	if DoesWindowNameExist(lblName) then
		LabelSetText(lblName, wtext)
		LabelSetTextColor(lblName, col.r or 255, col.g or 232, col.b or 70)
		WindowSetFontAlpha(lblName, 1.0)
		WindowClearAnchors(lblName)
		WindowAddAnchor(lblName, "bottom", winName, "bottom", 0, anchorY)
	end

	WindowSetShowing(winName, true)

	DamageWindow.ActiveSlots[slotIdx] = {
		seq      = DamageWindow.SpawnSeq,
		mobileId = mobileId,
		winName  = winName,
		lblName  = lblName,
		shdName  = shdName,
		anchorY  = anchorY,
		elapsed  = 0,
		alpha    = 1.0,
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
			slot.anchorY = slot.anchorY - (DamageWindow.FloatSpeed * dt)
			DamageWindow.AnchorY[slotIdx] = slot.anchorY

			if DoesWindowNameExist(slot.lblName) then
				WindowClearAnchors(slot.lblName)
				WindowAddAnchor(slot.lblName, "bottom", slot.winName, "bottom", 0, math.floor(slot.anchorY + 0.5))

				if slot.elapsed > DamageWindow.FadeStartSec then
					local alpha = math.max(0.0, 1.0 - ((slot.elapsed - DamageWindow.FadeStartSec) / fadeSpan))
					WindowSetFontAlpha(slot.lblName, alpha)
					if DoesWindowNameExist(slot.shdName) then
						WindowSetFontAlpha(slot.shdName, alpha * 0.92)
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
