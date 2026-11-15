----------------------------------------------------------------
-- Global Variables
----------------------------------------------------------------

EquipmentData = {}

EquipmentData.EQPOS_DRAG = 0
EquipmentData.EQPOS_RIGHTHAND = 1 -- wielding
EquipmentData.EQPOS_LEFTHAND = 2 
EquipmentData.EQPOS_FEET = 3 -- wearing
EquipmentData.EQPOS_LEGS = 4
EquipmentData.EQPOS_TORSO = 5 -- shirt
EquipmentData.EQPOS_HEAD = 6
EquipmentData.EQPOS_HANDS = 7
EquipmentData.EQPOS_FINGER1 = 8
EquipmentData.EQPOS_TALISMAN = 9
EquipmentData.EQPOS_NECK = 10
EquipmentData.EQPOS_HAIR = 11 
EquipmentData.EQPOS_WAIST = 12
EquipmentData.EQPOS_CHEST = 13 -- breastplate
EquipmentData.EQPOS_LWRIST = 14 
EquipmentData.EQPOS_RWRIST = 15
EquipmentData.EQPOS_FACIALHAIR = 16
EquipmentData.EQPOS_ABOVECHEST = 17
EquipmentData.EQPOS_EARS = 18
EquipmentData.EQPOS_ARMS = 19
EquipmentData.EQPOS_CAPE = 20
EquipmentData.EQPOS_BACKPACK = 21
EquipmentData.EQPOS_DRESS = 22
EquipmentData.EQPOS_SKIRT = 23
EquipmentData.EQPOS_FEETLEGS = 24
EquipmentData.EQPOS_RIDING = 25
EquipmentData.EQPOS_MAX = 26 
EquipmentData.EQPOS_SELLS = 26 
EquipmentData.EQPOS_INVENT = 27 
EquipmentData.EQPOS_BUYS = 28 
EquipmentData.EQPOS_BANK = 29 
EquipmentData.EQPOS_SHOP_MAX = 30            

EquipmentData.WEAPONABILITY_PRIMARY = 1
EquipmentData.WEAPONABILITY_SECONDARY = 2

EquipmentData.WEAPONABILITY_ABILITYOFFSET = 1000

EquipmentData.RegisteredAbilityIcons = {}
EquipmentData.CurrentWeaponAbilities = {}

function EquipmentData.Initialize()
	--Debug.Print("EquipmentData.Initialize")

	RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_RIGHTHAND)
	RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_LEFTHAND)
	WindowRegisterEventHandler( "Root", WindowData.PlayerEquipmentSlot.Event, "EquipmentData.UpdateWeaponAbilities")
	
	WindowRegisterEventHandler( "Root", SystemData.Events.ABILITY_DISPLAY_ACTIVE, "EquipmentData.ActivateAbility")
	WindowRegisterEventHandler( "Root", SystemData.Events.ABILITY_RESET, "EquipmentData.ResetAbility")
	
	-- Initialize weapon abilities
	EquipmentData.UpdateWeaponAbilities(true)

end

function EquipmentData.Shutdown()
	UnregisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_RIGHTHAND)
	UnregisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_LEFTHAND)	
end

function EquipmentData.UpdateAbilityIcon(iconWindow, moveId)
	iconId = moveId + EquipmentData.WEAPONABILITY_ABILITYOFFSET

	local texture, x, y = GetIconData( iconId )
	DynamicImageSetTextureDimensions(iconWindow.."SquareIcon", 44, 44)
	WindowSetDimensions(iconWindow.."SquareIcon", 44, 44)
	DynamicImageSetTexture( iconWindow.."SquareIcon", texture, x, y )	   
	DynamicImageSetTextureScale(iconWindow.."SquareIcon", 0.6875 )
	
	if( moveId ~= 0 ) then
		WindowSetShowing(iconWindow.."Disabled",false)
		ButtonSetDisabledFlag(iconWindow,false)
	else
		WindowSetShowing(iconWindow.."Disabled",true)
		ButtonSetDisabledFlag(iconWindow,true)
	end
end

function EquipmentData.RegisterWeaponAbilitySlot(iconWindow,type)
	EquipmentData.RegisteredAbilityIcons[iconWindow] = type	
	
	if( iconWindow ~= nil ) then
		if( EquipmentData.CurrentWeaponAbilities[type] ~= nil ) then
			EquipmentData.UpdateAbilityIcon(iconWindow,EquipmentData.CurrentWeaponAbilities[type])
		end
	end
end

function EquipmentData.UnregisterWeaponAbilitySlot(iconWindow)
	EquipmentData.RegisteredAbilityIcons[iconWindow] = nil	
end

function EquipmentData.UpdateWeaponAbilities(initialize)
	if( WindowData.UpdateInstanceId == EquipmentData.EQPOS_RIGHTHAND or
		WindowData.UpdateInstanceId == EquipmentData.EQPOS_LEFTHAND or
		initialize == true ) then		

		EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY] = 
			GetWeaponAbilityId(EquipmentData.WEAPONABILITY_PRIMARY);
		EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] = 
			GetWeaponAbilityId(EquipmentData.WEAPONABILITY_SECONDARY);			
		
		for iconWindow, type in pairs(EquipmentData.RegisteredAbilityIcons) do
			if( iconWindow ~= nil ) then
				EquipmentData.UpdateAbilityIcon(iconWindow,EquipmentData.CurrentWeaponAbilities[type])
			end
		end

		CharacterAbilities.UpdateWeaponAbilities()
	end
end

function EquipmentData.ActivateAbility()
	local abilityId = GameData.Abilities.ActiveAbility
	local type = GameData.Abilities.ActiveAbilityType
	
	--Debug.Print("Activate Ability: abilityId="..tostring(abilityId).." type="..tostring(type))
	
	if( type == SystemData.UserAction.TYPE_WEAPON_ABILITY ) then
		local abilityIndex = 0
		if( abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY] ) then
			abilityIndex = EquipmentData.WEAPONABILITY_PRIMARY
		elseif( abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] ) then
			abilityIndex = EquipmentData.WEAPONABILITY_SECONDARY
		end
		
		for iconWindow, index in pairs(EquipmentData.RegisteredAbilityIcons) do
			if( iconWindow ~= nil and index == abilityIndex ) then
				WindowSetTintColor(iconWindow.."SquareIcon",255,0,0)
			end
		end
	end
end

function EquipmentData.ResetAbility()
	for iconWindow, index in pairs(EquipmentData.RegisteredAbilityIcons) do
		if( iconWindow ~= nil ) then
			WindowSetTintColor(iconWindow.."SquareIcon",255,255,255)
		end
	end
end

function EquipmentData.UpdateItemIcon(elementIcon, item)
    if not elementIcon or not item or not DoesWindowNameExist(elementIcon) then
        return 45, 45, 1.0
    end

    local hueId   = item.hueId or 0
    local objType = tonumber(item.objectType) or tonumber(string.match(tostring(item.iconName or ""), "^(%d+)")) or 0

    -- Match CC / CC Beta C++ ObjectInfo (45x45 max bounding box) 1:1 while guaranteeing a persistent
    -- TileArt texture handle (so container UnregisterWindowData calls never invalidate Hotbar/Paperdoll icons).
    local reqFn = RequestLegacyTileArt or RequestTileArt
    if objType > 0 and reqFn then
        local cached = EquipmentData.TileArtCache[objType]
        if not cached then
            local ok, tex, tx, ty, sc, nw, nh = pcall(reqFn, objType, 45, 45)
            if ok and tex and tex ~= "" and nw and nw > 0 and nh and nh > 0 then
                cached = { tex = tex, sc = sc or 1.0, w = nw, h = nh }
                EquipmentData.TileArtCache[objType] = cached
            end
        end
        if cached then
            item.iconName  = cached.tex
            item.iconScale = cached.sc
            item.newWidth  = cached.w
            item.newHeight = cached.h
        end
    end

    local w  = tonumber(item.newWidth) or 44
    local h  = tonumber(item.newHeight) or 44
    local sc = tonumber(item.iconScale) or 1.0
    if w <= 0 then w = 44 end
    if h <= 0 then h = 44 end
    if sc <= 0 then sc = 1.0 end

    local tx, ty = 0, 0
    local iconStr = tostring(item.iconName or "")
    if objType > 0 and EquipmentData.GetLegacyBBox then
        local bb = EquipmentData.GetLegacyBBox(objType)
        if bb then
            tx, ty = bb.x, bb.y
            local maxDim = 40
            if bb.w <= maxDim and bb.h <= maxDim then
                sc = 1.0
                w  = bb.w
                h  = bb.h
            else
                sc = math.min(maxDim / bb.w, maxDim / bb.h)
                w  = math.max(1, math.floor(bb.w * sc + 0.5))
                h  = math.max(1, math.floor(bb.h * sc + 0.5))
            end
            item.newWidth  = w
            item.newHeight = h
            item.iconScale = sc
        end
    end

    WindowSetDimensions(elementIcon, w, h)
    DynamicImageSetTextureDimensions(elementIcon, w, h)
    DynamicImageSetTextureScale(elementIcon, sc)
    DynamicImageSetTexture(elementIcon, iconStr, tx, ty)

    DynamicImageSetCustomShader(elementIcon, "UOSpriteUIShader", { hueId, objType })
    DynamicImageSetTextureScale(elementIcon, sc)

    if item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
        WindowSetTintColor(elementIcon, tonumber(item.hue.r) or 255, tonumber(item.hue.g) or 255, tonumber(item.hue.b) or 255)
        local a = tonumber(item.hue.a) or 255
        if a <= 0 then a = 255 end
        WindowSetAlpha(elementIcon, a / 255)
    else
        WindowSetTintColor(elementIcon, 255, 255, 255)
        WindowSetAlpha(elementIcon, 1.0)
    end
    return w, h, sc
end

function EquipmentData.GetWeaponAbilityId(index)
	if (index == EquipmentData.WEAPONABILITY_PRIMARY or index == EquipmentData.WEAPONABILITY_SECONDARY) then
		if (EquipmentData.CurrentWeaponAbilities[index] == nil) then
			return 1
		end
		
		return EquipmentData.CurrentWeaponAbilities[index]
	end
	
	return 1
end