----------------------------------------------------------------
-- Artemis Bridge: ItemPropertiesBridge.lua
-- Provides C++ required ItemProperties tooltip window and
-- EquipmentData helper for rendering item sprites & hues.
----------------------------------------------------------------

EquipmentData = EquipmentData or {}
EquipmentData.EQPOS_DRAG       = 0
EquipmentData.EQPOS_RIGHTHAND  = 1
EquipmentData.EQPOS_LEFTHAND   = 2
EquipmentData.EQPOS_FEET       = 3
EquipmentData.EQPOS_LEGS       = 4
EquipmentData.EQPOS_TORSO      = 5
EquipmentData.EQPOS_HEAD       = 6
EquipmentData.EQPOS_HANDS      = 7
EquipmentData.EQPOS_FINGER1    = 8
EquipmentData.EQPOS_TALISMAN   = 9
EquipmentData.EQPOS_NECK       = 10
EquipmentData.EQPOS_HAIR       = 11
EquipmentData.EQPOS_WAIST      = 12
EquipmentData.EQPOS_CHEST      = 13
EquipmentData.EQPOS_LWRIST     = 14
EquipmentData.EQPOS_RWRIST     = 15
EquipmentData.EQPOS_FACIALHAIR = 16
EquipmentData.EQPOS_ABOVECHEST = 17
EquipmentData.EQPOS_EARS       = 18
EquipmentData.EQPOS_ARMS       = 19
EquipmentData.EQPOS_CAPE       = 20
EquipmentData.EQPOS_BACKPACK   = 21
EquipmentData.EQPOS_DRESS      = 22
EquipmentData.EQPOS_SKIRT      = 23
EquipmentData.EQPOS_FEETLEGS   = 24
EquipmentData.EQPOS_RIDING     = 25
EquipmentData.EQPOS_MAX        = 26
EquipmentData.EQPOS_BANK       = 29

EquipmentData.WEAPONABILITY_PRIMARY       = 1
EquipmentData.WEAPONABILITY_SECONDARY     = 2
EquipmentData.WEAPONABILITY_ABILITYOFFSET = 1000
EquipmentData.RegisteredAbilityIcons      = EquipmentData.RegisteredAbilityIcons or {}
EquipmentData.CurrentWeaponAbilities      = EquipmentData.CurrentWeaponAbilities or {}

-- [BUG-631] Cleanly rebind weapon-ability events on "Root" (Unregister -> Register) so UOSA C++
-- always dispatches to the latest (including HotbarSystem-wrapped) Lua handler functions.
function EquipmentData.RebindRootWeaponAbilityEvents()
    if not WindowRegisterEventHandler then return end
    if WindowData and WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot.Event then
        if WindowUnregisterEventHandler then
            pcall(WindowUnregisterEventHandler, "Root", WindowData.PlayerEquipmentSlot.Event)
        end
        pcall(WindowRegisterEventHandler, "Root", WindowData.PlayerEquipmentSlot.Event, "EquipmentData.UpdateWeaponAbilities")
    end
    if SystemData and SystemData.Events then
        if SystemData.Events.ABILITY_DISPLAY_ACTIVE then
            if WindowUnregisterEventHandler then
                pcall(WindowUnregisterEventHandler, "Root", SystemData.Events.ABILITY_DISPLAY_ACTIVE)
            end
            pcall(WindowRegisterEventHandler, "Root", SystemData.Events.ABILITY_DISPLAY_ACTIVE, "EquipmentData.ActivateAbility")
        end
        if SystemData.Events.ABILITY_RESET then
            if WindowUnregisterEventHandler then
                pcall(WindowUnregisterEventHandler, "Root", SystemData.Events.ABILITY_RESET)
            end
            pcall(WindowRegisterEventHandler, "Root", SystemData.Events.ABILITY_RESET, "EquipmentData.ResetAbility")
        end
    end
end

function EquipmentData.Initialize()
    if WindowData and WindowData.PlayerEquipmentSlot then
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_RIGHTHAND)
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_LEFTHAND)
    end
    EquipmentData.RebindRootWeaponAbilityEvents()
    EquipmentData.UpdateWeaponAbilities(true)
end

function EquipmentData.Shutdown()
    if WindowUnregisterEventHandler then
        if WindowData and WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot.Event then
            pcall(WindowUnregisterEventHandler, "Root", WindowData.PlayerEquipmentSlot.Event)
        end
        if SystemData and SystemData.Events then
            if SystemData.Events.ABILITY_DISPLAY_ACTIVE then
                pcall(WindowUnregisterEventHandler, "Root", SystemData.Events.ABILITY_DISPLAY_ACTIVE)
            end
            if SystemData.Events.ABILITY_RESET then
                pcall(WindowUnregisterEventHandler, "Root", SystemData.Events.ABILITY_RESET)
            end
        end
    end
    if WindowData and WindowData.PlayerEquipmentSlot then
        pcall(UnregisterWindowData, WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_RIGHTHAND)
        pcall(UnregisterWindowData, WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_LEFTHAND)
    end
end

function EquipmentData.UpdateAbilityIcon(iconWindow, moveId)
    if not iconWindow or not DoesWindowNameExist(iconWindow) then return end
    local iconId = (moveId or 0) + EquipmentData.WEAPONABILITY_ABILITYOFFSET
    local texture, x, y = GetIconData(iconId)
    local sq = iconWindow .. "SquareIcon"
    if DoesWindowNameExist(sq) then
        DynamicImageSetTextureDimensions(sq, 44, 44)
        WindowSetDimensions(sq, 44, 44)
        DynamicImageSetTexture(sq, texture or "", x or 0, y or 0)
        DynamicImageSetTextureScale(sq, 44.0 / 64.0)
    end
    if DoesWindowNameExist(iconWindow .. "Disabled") then
        WindowSetShowing(iconWindow .. "Disabled", false)
    end
    ButtonSetDisabledFlag(iconWindow, (moveId or 0) == 0)
end

function EquipmentData.RegisterWeaponAbilitySlot(iconWindow, type)
    EquipmentData.RegisteredAbilityIcons[iconWindow] = type
    if iconWindow and EquipmentData.CurrentWeaponAbilities[type] ~= nil then
        EquipmentData.UpdateAbilityIcon(iconWindow, EquipmentData.CurrentWeaponAbilities[type])
    end
end

function EquipmentData.UnregisterWeaponAbilitySlot(iconWindow)
    if iconWindow then
        EquipmentData.RegisteredAbilityIcons[iconWindow] = nil
    end
end

function EquipmentData.UpdateWeaponAbilities(initialize)
    if not GetWeaponAbilityId then return end
    local instId = WindowData and WindowData.UpdateInstanceId
    if initialize == true
        or instId == nil
        or instId == EquipmentData.EQPOS_RIGHTHAND
        or instId == EquipmentData.EQPOS_LEFTHAND then
        local ok1, live1 = pcall(GetWeaponAbilityId, EquipmentData.WEAPONABILITY_PRIMARY)
        local ok2, live2 = pcall(GetWeaponAbilityId, EquipmentData.WEAPONABILITY_SECONDARY)
        EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY]   = (ok1 and tonumber(live1)) or 0
        EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] = (ok2 and tonumber(live2)) or 0
        for iconWindow, type in pairs(EquipmentData.RegisteredAbilityIcons) do
            if iconWindow then
                EquipmentData.UpdateAbilityIcon(iconWindow, EquipmentData.CurrentWeaponAbilities[type])
            end
        end
        if CharacterAbilities and CharacterAbilities.UpdateWeaponAbilities then
            pcall(CharacterAbilities.UpdateWeaponAbilities)
        end
    end
end

function EquipmentData.ActivateAbility()
    if not GameData or not GameData.Abilities then return end
    local abilityId = tonumber(GameData.Abilities.ActiveAbility) or 0
    local type = GameData.Abilities.ActiveAbilityType
    if type == SystemData.UserAction.TYPE_WEAPON_ABILITY then
        local abilityIndex = 0
        if abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY] then
            abilityIndex = EquipmentData.WEAPONABILITY_PRIMARY
        elseif abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] then
            abilityIndex = EquipmentData.WEAPONABILITY_SECONDARY
        end
        -- [BUG-631] Self-repair stale weapon ability cache against live C++ GetWeaponAbilityId
        if abilityIndex == 0 and abilityId > 0 and GetWeaponAbilityId then
            local ok1, live1 = pcall(GetWeaponAbilityId, EquipmentData.WEAPONABILITY_PRIMARY)
            local ok2, live2 = pcall(GetWeaponAbilityId, EquipmentData.WEAPONABILITY_SECONDARY)
            local n1 = (ok1 and tonumber(live1)) or 0
            local n2 = (ok2 and tonumber(live2)) or 0
            if n1 ~= EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY]
                or n2 ~= EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] then
                EquipmentData.UpdateWeaponAbilities(true, true)
                if abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY] then
                    abilityIndex = EquipmentData.WEAPONABILITY_PRIMARY
                elseif abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] then
                    abilityIndex = EquipmentData.WEAPONABILITY_SECONDARY
                end
            end
        end
        for iconWindow, index in pairs(EquipmentData.RegisteredAbilityIcons) do
            if iconWindow and index == abilityIndex and DoesWindowNameExist(iconWindow .. "SquareIcon") then
                WindowSetTintColor(iconWindow .. "SquareIcon", 255, 0, 0)
            end
        end
    end
end

function EquipmentData.ResetAbility()
    for iconWindow, _ in pairs(EquipmentData.RegisteredAbilityIcons) do
        if iconWindow and DoesWindowNameExist(iconWindow .. "SquareIcon") then
            WindowSetTintColor(iconWindow .. "SquareIcon", 255, 255, 255)
        end
    end
end

function EquipmentData.GetWeaponAbilityId(index)
    if index == EquipmentData.WEAPONABILITY_PRIMARY or index == EquipmentData.WEAPONABILITY_SECONDARY then
        -- [BUG-631] Keep cached weapon ability aligned with live C++ state (double defense against stale display)
        if GetWeaponAbilityId then
            local ok, liveId = pcall(GetWeaponAbilityId, index)
            if ok and liveId ~= nil then
                local numLive = tonumber(liveId) or 0
                if EquipmentData.CurrentWeaponAbilities[index] ~= numLive then
                    EquipmentData.CurrentWeaponAbilities[index] = numLive
                end
                return numLive
            end
        end
        return EquipmentData.CurrentWeaponAbilities[index] or 1
    end
    return 1
end

EquipmentData.TileArtCache = {}
EquipmentData.LegacyBBoxCache = {}
EquipmentData.LegacyBBoxData = string.gsub([[
!!MM5"9l7"5g$"4g!"9l!!!!!!!!!!!!2",~!!!!!!!!!!!!!!!!!!!!!!!!!"Mg4":h!"9e4"&O!"MP5"9P!"9M4"&:!"9K5"9L!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!"Ma!">b1"=a1".N!!!!!!!!!!!!/"?b!"?c!"MH2"<G!"=H2"-8!"?J/"?J!!!!!!!!!!!!4")|!!!!!!!!!!!!!!!!!!!!!!!!!"Mg!"<g3";f3"*R!"MP!"<P
3";O3"*>!!!!!!!!!"CU!!!!5"=Y!!!!!!!!!!!!!!!!!"<C3";A!"<B3";B!"MC!"<B3";B!!<H2"<G!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"@p."@n!"Mp."3b!"@Z
."@X!"MZ."3L;"3L!"3L!"@Q."@O!"MQ."3C!!!!!!!!!"@^!!!!."@Z!!!!!!!!!!!!!"Mu!"Mu!"M|!"@M."@L!!Md!!Me!!MU!!MU!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!Me!!Mf!!MU!!MU!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mh,"Bk!"Ak,"6a-"@j""@k,"Bh!"Ak""@W-"AU!!@X-"AW
!!!!!!!!!!!!5"%x!!!!!!!!!!!!!!!!!!!!!!!!!!!!5"%x!!!!!!!!!!!!!!!!!"Mb!"Bc!"Mc!!!!!!!!!!!!!!!!!"MO5"9O!"9N5"%:!"9D4":E#$HA#$HA!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-"AY!"AY!!!!!!!!!!!!!"7G7"7G!!!!!!!!-"AO!"AO-"5g!"MO-"AM!"AM-"5@!";H+"79-"793";H!!!!!!!!!"@J."@J
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!3"){!!!!!!!!!!!!!!!!!!!!3"){!!!!!!!!!!!!!!!!!!!!3"){!!!!
!!!!!"Mg!";g3";g3")R!"MJ!";J3";J3")8!!!!!!!!!">U!!!!0">W!"MJ!";J3";J3")8!!!!!!!!!!!!!!!!!!!!!!!!!!!!3";y!!!!!";y!";G3";G!!!!!!!!!!!!
2"+}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"<U!!!!2"<U!"MC!"<C2"<C2"+2!!!!!!!!!"6a8"6a!!!!!!<H
2!<H!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ml!"Al-"Al-"5`!"Mm-"Am!"Am-"5a
!!!!!!!!!!!!-!AY!!AY-!AA!!AA!!!!-"Ay!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""Ig$!Jl!!Jo$!Jo!"Ay!"Mm-"Am!"Am$"Gg$"Fh/"P`5"EW!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!<H2!<H."@L!"?L2"+k!"M|!";>!";=!"<|3";>3";=2"<|2"+W!!!!!!!!!!!!!!!!2"+{!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"@L."@L!!<H2!<H2"+C!!!!!!!!!!!!2"+{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!=H1!=H-"Ay4"+-:"+-4"+9:"+9
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"AY!!!!-"AY!!!!-"5f!!!!!"AO!!!!-"AO!!!!!"7G7"7G+"77!";G-"787"7G!!!!!!!!!"ML!"AJ-"AK-"6>!"@L."@L."@L!"?L
!!!!!!!!!!!!5"%s!!!!!!!!!!!!!!!!5"7o#"7o#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!2"+}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!<H2!<H7!-EF"?D!!!!!"Mw
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!4"((3"A:!"BT*"DU,"BT!"DU!!!!!!!!!!!!#$HA#$HA!!!!!!!!!!!!/"-s!!8H6!8H!!!!!!!!!!!!!!!!!!!!!!!!
!!!!5"%s!!!!!!!!!!!!!!!!5"7o#"7o."-+/".-3"**3"**3"**!!224".8!!!!!!!!!!!!!!!!!">Q0">R!">E0">E!!!!!!!!1"*-!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ok+";a,"Dw!"Dw!"Dw!";;!"M;!";7!"79
1"==6"8;3";9!"AX!"?L/"?K/"?F!"?F/"?V!"Dw,"Dw!"Dw,"Dw!!!!!!!!1!02'!AI-!68,!79+!;<'!AB(!76-!9<#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!3"){
!!!!!!!!!!!!!!!!!!!!3"){!!!!!!!!!!!!!!!!!!!!3"){!"Mg!";g3";g3")R!";G3";G!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!!!!!!">U!!!!0">W!"MJ
!";J3";J3")8!"MJ!";J3";J3")8!!!!3";y!!!!!";y#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Mp!"Mp,"Bp!!B|!"Bq!"Bo,!B|,"Bo,"BZ
!"BZ!"B^,"B^+"Tf&";A#$HA#$HA!!!!!!!!!!!!5"%s!!!!!!!!!!!!!!!!5"7o#"7o!!!!!!!!!!!!!!!!!!!!#$HA#$HAh"*)^",0e"*),"*)4",0/"*)#$HA#$HA#$HA
#$HA!"Mk!">k0">k0"/X!"MS!">T0">S0"/C,!8:)!?>*!:9*!99+!9A&!?>0!14-!53,!5<*!9=*!9:%!CB)!;8+!8>#$HA*!;<%!B7#$HA#$HA!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"BZ!"BZ#$HA#$HA!!!!!!!!!!!!5"%s!!!!!!!!!!!!!!!!5"7o#"7oh"*)^",0e"*),"*)4",0/"*)d!9A!!9A#"389"38
!"7=7"7=#$HA!!!!!!!!!!!!2"+}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"<U!!!!2"<U!"MC
!"<C2"<C2"+2!!!!#$HA#$HA#$HA#$HA*!;F&"::&"::/"::/"::("?F("?H("?H!"MF$!FL'!@K$!FL#$HA#$HA!"Mf!"9f4":e4"&L@"AI""LI-"AH!"?G-"9B-"79!":G
!"Mg!"MP!">f0">f0"/Q!">S0">P!">e0">a!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mw!">w0">w0"/g!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR
!"Md!"Md!"Md'!;:(!=<.!44-!89#!B2!!G:-!68*!<3!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM)"9t!"<t
!!!!!!!!!"8Q6"8T!"MQ6"4Y="1j5"9t2"<t!"1j%"4Y6"4Y="1j%"4Y!"1j!!!!!!!!!!!!6"8=!"8=!!!!#$HA#$HA!!!!!!!!!">U!!!!0">W!!!!!!!!!">U!!!!0">W
!"MJ!";J3";J3")8!!!!!!!!!">U!!!!0">W!!!!!!!!!">U!!!!0">W!"MJ!";J3";J3")8#$HA#$HA#$HA#$HA#$HA&"CM&"CM&"CM&"CM!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!!!!!
!!!!!!!!!!!!!!!!#$HA!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!MM!"M86!8M!!8M!!M8!!MM!!MM!!MM!!MM#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM"!LL!"LL!"LL!"LL
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM""LL""LL!!MM""LL
""LL"!LL!!LL"!LL!!LL!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!"ML!!MM!!MM!!MM!"ML!!MM!!MM!!MM!"ML!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%!EA%!II!!MI%!IM!!II!!IM!!MI/"?E!"?E%"E=
%"II!"MI%!IM!"II!!IM!"MI="1>%!E70">E!"6E!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%"E6
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!QR!!QT!"QF!!Qc!"QS!"QS
!"QS!"PT!"PR!!Qc!!QT!!QC!!Qc!!QT!!QF!"OM!"MY!"PB!!PQ!"NP!"LB!"OZ!!OM!"PM!"PO!"NN!"ON!"PM"!Na!"PB!!Q`!"NM!!QD!!Q`"!PO!!QD!!QP!!QQ!"OD
!!Qa!"ON!"QO!"QQ!"ON!"PN!"ML!"MX!"OB!"NN!"MN!"LB!"NY!"NN!"NM!"ON!"MM!"NO""ML"!MY"!NB!!PN!!MY!!MD!!NP!!OR!"LA!!P^!!PN!"PN!"PN!"PN!"ON
!!PN""NY"!PD!"M1&"H1!"H0!!!!#$HAF"TbD"a9H"VI!!!!(!F|H"Tn!"Td)"_9!"SG!!!!!!F{!!M7!"M77!7M!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!7M#"To#$HA#$HA
!"1>!"MK!"MX!"PE!!QT!"QT%"KB!!P`!"QT#"NK!"QN!"NQ!"QO#"NK#!O^$"MB"!NC!"NA""MW!"MX""ML"!MY!"MM!!NC""MM!!MM""NM""ML)"H@!"F=!"IR'!HR'!DO
("A:!"ED+"DB""MW!"NA""MW!"NA"!NC!"NA""MW!"MX""ML"!MY!"MM!!NC""MM!!MM""NM""ML)"H@!"F=!"IR'!HR'!DO("A:!"ED+"DB!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!"MX"!NC!"MX"!NC!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"ML$"MM$"ML'!HR$"ML$"MM$"ML$"ML$"MM$"ML
="1>!"1>="1>!"1>="1A!"1A!"1>="1>="1>!"1>!"II!"II"!NC!"NA""MW!"MX""ML"!MY!"MM!!NC""MM!!MM""NM""ML)"H@!"F=!"IR'!DO("A:!"ED+"DB""MW!"NA
!"MX"!NC!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
#$HA#$HA#$HA#$HA#$HA#$HA!"MY!"NM!"NB!"ML#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md
!"Md!"Md!"MR!"Md!"Md!"Md!"Md!"Md!"Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MY+"CS!"DS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!"Md!"MS!"Md
!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MR!"Md!"Md!"Md!"MW+"CS!"CS!"MH!"MS!"MS!"Md!"MS!"MS!"MH!"MW!"Md!"Md!"Md!"MS!"MS!"MR!"Md!"MS!"MS!"MH
!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!"MM!"MM!"Md!"Md!"MM!"ML!"Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MX+"CS!"CS!"MR!"Md
!"Md!"Md!"MR!"Md!"Md!"Md!"Md+"CS!"CS!"ML!"ML!"Md!"Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md
!"Md!!!!!"My!!!!!"MR!"Md!"Md!"Md!"Md!"Md!"MS!"MS!"MT!"Md!"MS!"MS!"MR!"Md!"Md!"Md!!!!!"My!!!!!"MM!"MM!"Md!"Md!!MW!"My!!!!!"Md!"Md!"Md
!"MS!"MS!"MM!!C^+"CT!"MM!"MM!!C^+"CT!"MN!"MW!"CT!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ#$HA#$HA#$HA#$HA#$HA0"7F!"?R/"?R#"J|!"Md#$HA#$HA#$HA
#$HA!"MR!"Md!"9|>!D~!!!!!!!!!!E~5"9|!"9y5"9y!"9n5"9n!"9k5"9k!"9c5"9c!"9`5"9`!"9X5"9X!"9V5"9V!"9S5"9S!"9Q5"9Q!"9R5"9R!"9P5"9P5"9|!!D~
!!!!!!!!!"9|)!E~5"9y!"9y5"9m!"9m5"9k!"9k5"9c!"9c5"9`!"9`5"9X!"9X5"9U!"9U5"9S!"9S5"9P!"9P5"9R!"9R5"9O!"9O#$HA#$HA#$HA#$HA!!MM#$HA#$HA
#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Md!"Mj!":j3";i5"%S!":j5"9i!":i"";i!":i;";i!":i!";i
3";i;":j3";i!":h3";i!":i3";i%":i>">~)"S~)">~!!>~6!>~!!>~!!>~!!>~:">~!!>~!">~6!>~6!>~6!>~!!=~6!>~!!>~6!>~#">~#"IY#";Y2":Y2",T#"8V4"8V
""Kb"":b3":b3")R!";c3";c!";c"";c!";c=";c!";c"";c3";c;";c3";c!";c3";c!";c3";c!";c!"Md!"=h2"<g#$HA!"Me!"Me!"ML!"MSA">Y!"@`!">PA">P%">@
F">?$">Y0">`0">P#">P5">A*">?!";g3";g4")a#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA1"Ov5"Ki3"Ov3"Ki!!!!!!!!1"Lx4"Ip!!!!6"Lx6"Ip
!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA6"CK#"?I""CI9"?I""9g7"Aa4"9g!"Aa!"MX!"9X5"9X4"'I!":X4":X4!9X"!9X4!:X!!:X4!'K!"9L5"9L8"<i#!<i
%"<i@!<i9"AE""AE""AE8"AE'"483";9!"M9!";9!!!!!!!!1"'p!!!!!!!!!!!!!!!!8"'p!!!!!!!!8"'p!!!!!!!!1"'p!!!!!!!!!!!!!!!!!!L|!!!!'!?b!"JU$"HU
!!UQ""Ix!!!!("DO#"EO!"3L;"3L!"?R/"?R!"3L;"3L!"?R/"?R!"3L;"3L/"?R!"?R!"3L;"3L!"?R/"?R!"?P/"?P+!78+!5:(!;9+!76-!22,!22+!7:,!AG'!=@!!DF
*!88!!AE,!34+!77!"BD&!>@!!!!!!!!!!!!!!!!!"IA!"I:,"84!!MM!"MT!"MT!"MT!"MT#$HA-"5<!!!!=#wm!!!!=#ygB%tdC%xd!!!!!!!!!!!!!!!!!!!!!!!!:"|~
!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"#t!!!!!!!!!!!!!!!!#"#t!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!#$HA#$HA#$HA."2,."2,."2,."2,%"Dm&"Dm/"91,"911"3(/"3(6"-)6"-)4"*)2"122"12/"72!"6e!"6d!"6a""6d)"/T!"7f!"6e)"/W8"6a7"7e7"7e
7"7f*";6.":5+"35#$HA0"8:&"BD&"BD/"8:0!*+4"*,7"*,4"*,7"*,4"*,7"(-9"(22"023"074"0=7"(24"023"072"0=9"++*"++*",,8",,5".2+"6<1"7@,"4:$"EN
/"<:1".2."30."305",0/"64/"167"(-1"1)2"1*4"-'."2//"10/"2/."11)!IM8!IM'"=;*"=;4!(-."/02"/0'"++<"++3"0=3"074"029"(25"-/."3/1"*,4!(-$!HF
&!HF%!EH&!HH5"(*6"*+4"((/!3/("=;*"=;6!-2."30."30."30."30."30/"622"0./"723"22-"622"0./"72/"221"201"001"201"000"65(!8:1"**."1.1".2'!A?
0!,-3!,.5".2,"31-!31/"657"++3"+++",,8",,("++<"++."/-,!08,!.8,!08,!08,!085!.85!.85!.85!.85!.8,"1A,"->,"2A,"2A,"2A2"1A6"->1"2A1"2A1"2A
4"(34"(34"(34"'F4"'F4"'F:!.;:!.;:!.;:!.;."30'!.;'!.;'!.;'!.;(">8!!!!!!!!#$HA0".90".90".90".92",;-"6E4"(0."6s1"0@1"0<."?d*"7<)"7<("7<
%"Cj#"7<""7<!"7<#"?d2"7<0"7<0"7<("Cj9"7<7"7<7"7<!"Hq0">U/"+//"+//"+/,"+/-"+/,"+/'"Hq!">U5"+/5"+/5"+/7"+/8"+/7"+/"!Fv%!Cv"!Dt'!?t(!Fv
(!Cv*!Dt*!?t#$HA"!cc!!cc("@.*";9*";9!!LW!!Jb!!LW$"Jb!!Jb!!LW$"Jb!!LW!!LW!!Jb!!Jb!!LW!!Jd!!Jd!!LW$!Jd$!Jd!!LW4";;6";;"!;;9!;;!!N{$!Mf
!"Iu!!!!!!N{!!Mf&"Iu!!!!!!Nf!"Iu!!N{!!!!!!N{!!!!!!Nf&"Iu!!!!!!N{!!N{!!!!!!N{!!!!!!Jf!"Iu!!N{!!!!%!Jf&"Iu!!Nf!"Iu!!N{!!!!!!N{!!!!.!;;
6";;"!;;9!;;#$HA,"Bz,"Bz!!Cz!!Cz,"Bz!!Cz,"Bz!!Cz+"9:+"9:,"99)";;*":2,",97"-;#$HA#$HA#$HA!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LL
!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!MM!!MM!!MM!!MM!!MM&!B8&"B86"8B!"8B!!MM!!MM!!MM&!B8&"B86"8B!"8B*"DD!"CB!!CB+!CB!!MM%!ED%"ED*"DC
!"DC%"IH!"IH!!IH%!IH!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH%!ED%"ED*!DE!!DE%!II!!HI!!IH&!HI!!MM!!MM!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH
+"CB!"CB!!CB+!CB!!MM#$HA#$HA!"MX!"MO""LO!"M^!"M_""LZ!"MY!"MP!"MO!"M^!"M^!"M^!!MZ!!MZ!!MX!!MX'"GT!"GT!"M_+":E+"9F7"7E!"7F!"DQ+"CQ+"CO
!"DO+"9:#$HA2!,?2!,?2!,?-!6H-!6H-!6H!!!!!!!!!!!!!!!!!!!!!!!!.!6v.!6v.!6v#$HA#$HA#$HA&"CN&"CN*":Y+":Y+":L*":L9"Cb?"Cb%"EW%"EW!!EV%"EG
%"EG!!EF%"EW#$HA%"E^!"MP!"MP!"Mg!"Mg!"SX&"NU!"SX!"MU.!>N1"3:."=E4"16,!AX"!BX""@P-"@P#$HA>">o?">o<"?a@"?a!">j$">j!!=Y$!=Y#";Y#";Y#"9R
!"9R!";^!";^"";O!";O1"0<&!AH%"A=%!BA+!@J&"BC&!EE(!AH)"A=(!BA%!@J("BC%!EE("FW("JN)"LL(!HV'"OO(!HK(!HZ("MP("OP(!HK(!IW*"LL%!LN#!Na+"LN
+"MN-!MN;"Uf0"Zm"!GX/"IN*"NN%!HV/"OO%!HK%!HZ0"MP."OP%!HK$!IW/"LL$!LN$!Ma."LN-"MN-!MN*"Uf0"Zm!!!!#!Lv!!!!!!Lv,!7<,!7<&!CF&!CF&!CF&!CF
&"CD&"CD&"CC&"CC&"BC'"BC&"DB%"DB,!7<,!7<.!6D+!6D.!6D+!6D.!6D+!6D.!6D+!6D.!6D+!6D.!6D+!6D,!7<,!7<,!7<,!7<,!7<,!7<.!6D+!6D.!6D+!6D,!7<
,!7<.!6D+!6D,!7<,!7<.!6D+!6D,!7<,!7<,!7<,!7<.!6D+!6D,!7<,!7<.!6D+!6D,!7<,!7<.!6D+!6D.!6D+!6D-!5C-!5C-!6D,!6D/!2@.!2@/!3@-!3@.!5C,!5C
-!5C-!5C/!3A-!3A-!5C-!5C.!4B-!4B-!5C-!5C.!4B-!4B/!3@-!3@-!6D,!6D.!4C-!4C-!5C-!5C.!4B-!4B-!6D,!6D-!5C-!5C/!3@-!3@.!4B-!4B-!5C-!5C-!6D
,!6D-!6D,!6D-!5C-!5C.!4C-!4C-!5C-!5C.!4B-!4B-!5C-!5C,!7<,!7<,!7<,!7<#$HA,!MJ!!MJ*"Ds""Ds+!Cy!!Cy+"MK9"Hh:"Hh/!JJ!!JJ?">n>">nA">a<">a
%!0J'"Hq!">_!"Hq0">_-"@d#"@d3":p!!!!!"7n!":p!!!!7"7n!!!!$"M?'"JT%"M?""JT'"GR'"KU("HT&"JP*"NZ("PQ-"<;*"=:4"9B!"9B&"-H<"-H2"+G2"+G("*C
="*C2"*A3"*A,!7<,!7<-":@-":6(":@("^P(":6("^P&"<;("^P("^P("=:!!Xn!!Xn&";A'";A%"@C#"@B#"Ja""Ja#"Jk"!Jv""K^!!Kv#!Jv&"206"1/'"@=&"?A&"C?
(";2)"A5,"A5="+)."-+."-+="+))"@C("CD8!10'"101"-,,";84"-@'"DD1".-:".-8"/4/"-1:"++1",,%"GF*"9:0".B."++6",,:"0/."0/,"7m,!6M?"/*(".*7"/+
8".+""KX$"GV("?=#"IN&"bQ""IE""KW$"GV#"IQ#"IQ!"LZ%"aV!"Mf!"Mf!"Mn!"Ms("?=-"NR!!!!!!!!;"EN!!!!#"eh$"@b$"Jl%"Od&"_s!!!!-"`T'"UI&!btG"^j
*"Zb$"PT'"NY/"Nb&"RQ!!!!)"<^!!!!J"cu!!CB*!DE,!@G#!=B*!>@,!A<7!79!!7C'!::*"5<*!;<$">N""?M'"DK$"DK""Lb+"CQ!"CQ&"aQ#"JQ-"?C!"IG#$HA#"GL
!"LT!"EJ$"FJ#"JE%"Dm!"Ll!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!""Em""@c!!!!5"9}!!!!?!Ny!!!!!"9|!!!!!"Nt%"G=$"FI2"44""FE'"A?!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"JE""M_
1"0-0"0,."2/*":0*";56!UT4"09%"=4%"7<*"17&"A/4"46)":4)"??-"8>,"=20"11$"0->",+1".01!+2<"My%"ju%"Tj"!my'"kv2"My/"ju@"Vj/!my,"kv#"EU/"1@
(!@D+"87)";.*";;,"9:)";>(":@."ZM("^P!!!!!!!!&"CC'"@@!!!!!!!!!!!!!!!!!!!!("<9*";2."gL)"hU8"SJ#$HA'"e`#"dQ!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!"4e!!!!!!!!!!!!!!!!!!!!!!!!!!!!E"BH!!!!!!!!#"KS!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!"?1!!!!!!!!!!!!-"A}!!!!!!!!!!!!!"CA7"7_!!!!!!!!!!!!!!!!!!!!!",W?"0l!!!!!!!!!!!!!!!!!!!!E"*M!!!!!"Na!"(*!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"L7!!!!!"+e!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!_"0Gk";O%"GO&"DD!!Nf&"Iu!!N{!!!!!!N{!!!!#$HA!!!!!!!!!!!!$"UO0"UM*";5+":00!UTV"PK6"PJ/"2/."0-/"0,%"HR("EU#$HA#$HA!"BA)!EC!!ML!!BC
:"*)1"*))"*)7"*)!!BC!"45,"95,"BB9"59*!92-"=C*">71"_W*"`W%!F|%!F|%!F|%!F|%!F|#$HA#$HA-"7,-"7,-$73-"75-"75-"73-"72-"7/-"7*!!CE40**-"8>
+"?Y*"?Y*"=5""TSD"TS+"55."66*"551"44-"76."76-";8*"=50".0=".*0"10."100"aU(!-9:!-9)!+,:!+,$"087"08("-9:"-;1"-;1"-;1"-91"-92"+-1"+-0"08
."08#$HA#$HA#$HA%"555"55&"550"-.4"-.7"(*)"-.7"-.9"04$"15'"FF2"//-"))8")/*"30/"302"30/"4;4"'3)"(1-",2,",2;".14"*0-"(00"(58"(10".50".5
0".50".5!":Q!":Q!":Q+"741"74+"741"74+"741"74+"74/"46+!CO)!CO.!=I.!=I,"EN$"EN,"EN$"EN,"062"14,"76,"7:,"062"14,"76,"7:,"062"14,"76,"7:
'"BZ$"An'"Dm&"AY#$HA#$HA""NS%"KP""MT""KP#$HA#$HA,"44,"44,"44,"41,"41,"41'"??'"??'"??*":1*":1*":1'"??'"??'"??("FV!!^{!!^{!"FV!!!!!"Mr
!"Mr!!!!("++("34/"160"/2-!;L1"436",06"-/-";B,"EN/"4:1!7@/"2<."6<!!JC!!JC-";B#$HA%";;/";;V"PN/"PND!TT!!TT!!!!!!!!!"Mr!"Mr!!!!!!!!!!^{
!!My!"FV("FV!!My!!^{#$HA#$HA#$HA#$HA2"*/)"BA/"1/)";33"9_!!!!7"7`!"7`5"7`#"7`7"5U7"5U7"5U#"5U#$HA"";u&!0j!"7Y!!7V!!7V!"7Y1"3TG"7^6"7>
3"73&"73."1L0"2J0"1L-"2J.!1S0!1S0!2S-!2S1"28,"281"2L,"2L!!**0"0-2"0-7"+*3"+*#"1Y$"-Y#"9_#"9_(!DD#!DD$!CB(!CB!!MA'!T@*!T@(!F:!"F9$"JN
)!=f)!=f)!=f4"6H%"6H5"55%"55+"=d'"=d("Aw("Aw$"JN!"JN!"II%"II)"<k*"<k'"@o("@o3"9_%"II/"305"%$5"%,("A95"%$5"%,("A95"%)5"/1("A>-"74'"74
-"74'"74-"74'"74-"74,"46)!(5-"*0C"(16",27",2*".11"*0="(07"(53"(1#$HA."*2."*2."*2."*2."*2."*2."*2."*2."*2;"'',"&&7"&&2"&&-"&&-"&&C"&&
@"%%;"%%3"&&."%%3"%%9"%&="%$C"%%("%%."%%6"%%:")(3"()."()'"+.>"*(9"&&3"''/"&',")(3"'':"''@"(('"((."((4"))<"''!!,*!!,+#$HA#"YU("bP""=L
!!Ee#"Kn1"NMV"NM,"74-"6.#$HA."33."33'!A@("=?!!D90"94+"947"?:'"?:5"94!"941"<8""<80":6#":6C!JF'"JF."54*"54'!,,'!,,4"(13")23")33")24"(3
4")14")34")37"""0!56'!564"74'"742!??G!??S"^R("^R0"65!!!!!!!!!!!!!!!!!!!!!!!!+"65%!F|%!F|%!F|%!F|%!F|""Gt""Gt("Fu("Fu!"Fq!"Fg#$HA3"+1
7"+,5"&&)"<..").4"'34"4.6"(*+"2,,"+,/"'37"*0("6)3"/-/"0/4"&&+"86+"5,2".57"+),";-,"0.)"./5"-*0"(+-",1#$HA#$HA#$HA."3W;"3W1"5W!"7X-"3V
!"5W9!5W0"4W5"57."00."006"**8"**-"4A)";8&"04:"15("FF1"-24"55-"77!!FF0";;%"G>+"FF-!;L-"9F+"9F&"CO#$HA#$HA+"441"44."3:+".17".1#$HA#$HA
2"-.0"-.0"88)"88+"+34"+3*"395"))#$HA1",3'"1*5"410"/0)"*&7"13,"103"1*1"-)e"8Le"8De"8Je"8K!"8L!"8D!"8J!"8K;"3W!!Be,!Be!"3W!!!!4":u!":u
!!!!!!!!4":w!":w!!!!B"=w4"Lr$"Lp"!Ow#$HA!!MG'"?3!"LG/!?K!!MM!!?K!!ME'!@1!!LE/".10"020"-/,"024"///"66#$HA5".25".25".24".21",34"--7"--
/!--2!--1"*-4"*-8"*-7"*-1"+,%!++2"*02"*02"*01"43."43,"Wt""Wt/!;L!!:L'",'*"(-("+,/"+*'"','",*!!!!%"Ip%"Ip%"Ip!!!!!"Ip!"Ip!"Ip!"Mf!"Mf
!"Mf-";85"))3".*#!GB%!GB2"/7."/72"-/2",/1"./0"./5"0.5"0.0"30*"202"122"126"14+"14-",/9",/&"336"33("bP$"bP&"_R-"88&"G>*!20*!2//"2..!,-
'!231"31)"20)"20,"00*"+,*"88""G>."6H."6H-"?I("<F)"0J6"0J*"0J6"0J-"1)."1)="*2'"*20",,3",,+"($<"($1"./1"./(">:&">:6"+-5"+-,"-)6"-)!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"GD$"DG!"Ed!"Ed!"Il,":i!"Bq,":i!"Bq-"L~3"F~-"L~%"T~!!!!!!!!!!!!!!!!!"MG!"MG)"Ed)"Ed%"Il)":i,"Bq)":i,"Bq
'"GD'!DG1"311"8,0",,3")*3"++3"*+-"+5:"&'."5-!">>*"5E*"<<(!).(!,.;!,.>!).2">>2"5E+"<<+"89#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!"Mf!"Mf!"Mf#$HA#$HA#$HA#$HA#$HA"":=#"99#"7C3":=3"996"7C#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&!I:
!!NK!!Nf!!8y!"I:!"NK!"Nf7!8y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!N"MyK"My2"NV;"NV:"ED<"ED*"j<<"B5"!=b"!=b"!=b$"Tp#$HA#$HA#$HA,">=*"=7/">>
1"'4*"906"--:"++3"++6"--#$HA#$HA#$HA#$HA."WS1"GG("@G+"DG!"ES)"ES#$HA9"429"42)"QO8"6C5"?H)"TO)"QO:!6?:!6?%!KT0!@H%!KT#!MX%!KW'"??("?@
("@A!"GA!"GA3!$S3!$S.!)X.!*X.!/X.!5^.!;a"!6?"!6?"!9D"!@H"!KT"!MX"!KW4"??3"?@3"?@""W@""W@7!$S7!%T7!)X6!*X1!/X+!5^%!;a%"@1%"@1%"@@!!@F
!!@F!!@F!!CF!!HF!!@F=!%*:!(*7!+,/!34.!%*.!(*.!+,.!340$DE0"DF0"DK0"DU0"WK0"SF0"FFP*$%I*+,>"873"A:'"MJ#$HAx$#cw"$fw"8fw"Pf!!!!F*$%F"+,
D"87F"A:F"MJF"MJ!!!!!!!!j"9fL"Tf!!!!#$HA#$HA#$HA$>.X$"/Z#"0Y$".P$".P!!!!=".X<"/Z<"0Y=".P=".P!!!!#$HA#$HA#$HA#$HA#$HA#$HA1"3D+"3D."9J
'":K."9H("9H1"3H+"3H-">T$"=S0"8K'"8K-"5V-"6V+"7V-"7U/"9N'":N2"2N,"1O/"=S#"=T0"BV!"BV.!9P(!9P.!9P(!9P0"3K,"2J*!:v*!:v*!Dx!!!!!!!!!!!!
!!!!#$HA0"Zh0"Zh0"Zh0"Zh!!Mg!!Mb!!Mg!!MbG"DEF#DFF"DKF"DU2"WK6"SFD"FF!!IJ!!IM!!IN!!IN!!IN!!IN&!IJ&!IM&!IN&!IN&!IN&!IN!!8X!!9Z!!<X!!BZ
!!EZ!!NZ!!Sc!!Sc!!Sc!!Sc!!ScH!ScH!ScH!ScH!ScH!Sc>%nm="nm>"no@"mm?"kn@"ml!"Kc#"Kc!"MS!"MS!!MM!!MM!!MM!!MM!!MM!!MM)"48("?A$!JX#"K|$!Gb
$!=E!!CV#$HAJ"Pr1"^h#"Ms!!!!""Pr0"^hL"Ms!!!!$!K^&"ON'"PP&!K^0"ON."PP(!L`1"QU0!RR!!L`#"QU#!RR""LJ#"QR!"LJ!"QR!"MN""RT!"MN!"RT,!EC!!EC
!!!!!!!!*"/v!!!!8"Y^("_Y6"_Z*"Y_)"^^)"Z^'"^Z("`^7"^^8"Z^6"`Y9"^Z0"7?("II'"CL""II)"CL$!Lb&!SX"!QU'"Qh."SX%"X`%!@I("BC%!EE%!@I("BC%!EE
#$HA,"8-!!IC!!9I!!MK#!J6!!MI6!8I&!HC!!MM#$HA&!Ep%!Ep&"Ea%"Ea#$HA"!Mw!!Dw!!.f"!Mr!!Fr!!0b*";g1"/H1"+E."3E-"2F$"KR#$HA#"J;)"997"5'-"7C
/";//"m;!!!!!"Mz!!!!!!/r#!Lw"!A|#$HA!!!!!!!!!!!!!!!!!!!!!!!!.!B}!!Lw#$HA5":q!"O}!!Ei!!!!!!!!!!!!!!!!!!!!#$HA0"`k0"`k?"=e?"=h?"=n*!<L
!"AC%"GK*"EA)!EE!"KL-"A?."A:*!<L."AC$"GK!"EA"!EE$"KL""A?!"A:!!!!$"KL!!!!!"A:'"+@4"(?#$HA!!!!!!!!!"J~!!!!!!!!#$HA"!LM!!MM!"8:!";;!!NN
"!MM8"7:/"@B0"5;"!LM"!MM7"8:4";;!!NN!!MM!"7:!"@B+"5;#$HA*!BA/!?D5"9A%"IJ!!MM!!KK!!KK!!MM!!!!%"BB!"EF!"<C#!BA!!?D!"9A!"IJ!!MM#!KK#!KK
!!MM!!!!("BB)"EF2"<C5!&|,"9(5"):/"35."350"%5,"242"24*"9(!!!!1"1u!!!!!!!!!!!!!!!!(!;E3!;E$!GQ#!GQ("1+""1+#!*-"!*-#$HA!!!!!!!!!!!!!!!!
!!!!+"14#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-"0B2"0B""M~!!!!!!3w"!M|!!=|!"Cz!!!!
!!!!!"Cz0!>>!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!;!mu!!FP9"EN!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"lt!!MM!!MM!!MM!!MM!!MM#$HA
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM
!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA'"Ho!"Nu!"Gm-"Cf!!Ot!!Ng("GS!"KK
1!>Y!!Nl!!AZ"!Mo!!Ib1">a!!Nm!!?a."@?!!FF."@B!!KN$"HB)">4,"96+"75)"EA+"63+"93$"E>+"650".1+"<:!!MM#$HA8"-1*"-13"12+"12+"76-"76""Lb!"Lo
""Lo!"Lb#$HA#$HA#$HA#$HA!!MM#$HA!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"99#$HA
#$HA0"/H."3E1"2F""KR!!!!!"1u!!!!!!!!!!!!!!!!&"??("??0"99-"403"40'"BA&"BA,"77%"AA&"A@&"A@$">:0">:#!>>/!>>)"442"44-"492"49%"666"662":9
)":95"/1<!1N6!3O%"BB,"BC4"/1"!1N&!3O&"BB'"BC/"97-"99("0-:"1F3!7L5"9I-"IA-"DE*"97-"99$"1F%!7L!"9I$"IA("DE*"<7+"99("0-9"2H3!7L5"9K."EB
."DD)"<7+"99$"2H%!7L!"9K&"EB%"DD."..6"..:"0N%"0N6"7G""7G5"3I'"3F+"99*"DC$"DC)"<7*"<7-"IC%"IC+"99#$HA3"MMU"MM3"--3"--C"TT""TT$"9:1"9:
'"7<1"7<%"693"69*"584"58!"@A4!@A$":=4":=+"230"232"-10"-12"-/0"-/3"+34"+31".20".2)"?;("FB/".4+"2,*"87%!CE("CE'"?;-"872".4#"FB."-/9"-/
#$HA#$HA#$HA)"7*/"7*3",-0",-6"-80"-8."780"78/"6B+"6B&!C?3"52,"*/,"*/,"*/,"*+4"(34"(34"(34"(0;"&0;"&0;"&0<"%+("642"64!";:2";:'!;=.!;=
.!WNN!WN-"052"05("97/"97#$HA#$HA#$HA#$HA#$HA&"TM#$HA#$HA#$HA#$HA."6.(!NM1"25."./)"@=-"6.!!NM0"253"./,"@=#$HA!!!!2"<>0">;!!MM%!IM$!JM
!!MM!!MM,!BD*!DB-!p_(!E6!!ON"!N9!!ON!!OO!!OO!!OO"!H8"!H8!!OH!!OO!!OO!!FD!!D=-!0,!!CF!!OO!!LO!"6@"!ON!"5G!!JN!"16!"=>!">;."-+!"NN!!!!
!!OO!!OO!!OO!!OO!!OO!!OO!!OO!!OO!!}{!!OO!!OO!!OO!!OO!!}}!"}{!!}}!!NN!!NN!!NN!!NN!!!!!!!!!!!!$"Pm!!NN!!NN!"I<#$HA#$HA#$HA#$HA!"LL!!MM
!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM
!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"MR!"Mx!!MM!"My!"Mk!!MM!!MM#"Kh!"Kg1",3!!!!!!!!
!"LL!!MM!!MM!"LL1!.L/!.L+"=='"=='"?>)"?>-"32/"32("?>,"?>'"?>)"?>,"4:0"4:1"33+"33#!7Q."883!9R)"884"/&,"/&,"40/"40-"6.-"<<#!HF%!HF'"<<
&"C1$"HI&"C1$"HI!!Bq!!!!!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LLM"Cl!!!!!"HX&"UN+"BA0"99+"99#$HA!"Cl!!!!N!Bq!!!!!"Mk!"Mx!!!!!!MM!!MM!!MM!"My
!!!!F"7M4";Y#$HA#$HA#$HA#$HA&"(/A"(/,"79,"79""UN""BA#$HA#$HA#$HA&"63."63&":8*":8*"=?("=?&"@<*"@<&!DD&!DD/"0*5"0*."63,"630",08",0,"?A
)"?A/"<A)"<A)"566"56,"..:"..-!;L!!!!!!!!#"Kx!!!!!!MM!!MM!!MM!!!!!"My!!!!!"Mk!!MM#$HA#$HA:"3a8"3a$"3a""3a:".e=".e$".e'".e9"5f5"5f%"5f
!"5f:"4n4"7u$"7u!"4n)">I(">I,"7W,"7W,"7W,"7W)">I(">I)">I(">I,"7W,"7W,"7W,"7W)">I(">I)">I(">I)">I(">I)">I(">I8"4f7"4b7"6e8"6Z8"6z5"9x
5"8n8"6z5"9x5"8n8"6z5"9y5"8o7"*.8"6v5"9p8"6q5"9r6"8{5"9}6"8p#"8p2"<o2"<o!!!!!!!!4":i4":i#"3e9"3e8"6p5"8Y8"6p5"8Y8"6l0"8^8"6q5"8_8"6q
5"8_8"6q5"8_8"6v5"8m!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(!Ft!!Ft(!Ft!!Ft(!Ft!!Ft(!Ft!!Ft)!Es!!Es)!Es!!Es$!Jz!!Jz$!Jz!!Jz$!Jz!!Jz$!Jz!!Jz
$!Jz!!Jz$!Jz!!Jz!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$!J}!!J}$!J}!!J}$!J}
!!J}$!J}!!J}/!?r!!?r/!?r!!?r/!?r!!?r/!?r!!?r>"&;+"&;/"25/"25/"25/"25/"25/"25/"25/"25/"25/"25/"25)"@8)"@8)"@8)"@8,"6),"6).!7.-!7.&"AC
."30!!!!!!!!""8Y!"6p""8Y!"6p'"8^!"6l""8_!"6q""8_!"6q""8_!"6q""8m!"6v""8n!"9x!"6z""8n!"9x!"6z""8o!"9y!"6z."*.!"9p!"6v!"9r!"6q#"8p!"9}
!"8{!":i!":i!!!!!!!!!"<o!"<o$"4b#"4f!"6Z""6e>"&;+"&;%"EE*":9+"99!!Wi!!Wi!!Wi5"*z!!=Q!!=Q!!=Q#$HA""J<!!!!!!!!.!@@-!A@7!-98"4B7!2B!"FE
7"-:!!!!!!!!!!!!!!!!!!!!"!LY"!LY"!LY"!LY"!LY)"EX)"EX)"EX)"EX)"EX)"Fa)"Fa)"Fa)"Fa)"Fan!gen!gem!Rfi!3e!!Mg!!MP!!MQ!!MR!!MP!!Mg5")z."28
&":5#$HA#$HA!!A@+!-9#"4B&!2B("FE&"3;!!@@!!!!!!!!!!!!!!!!!!!!!!LY!!LY!!LY!!LY!!LY!"ER!"ER!"ER!"ER!"ER!"Fa!"Fa!"Fa!"Fa!"Fa#!ge#!ge6!Rf
Y!3e#$HA#$HA#$HA0!774!:>;"84""LM8"-97"4?7")8!"987"$(!!!!!!!!!!!!!!!!!!!!,"GT,"GT,"GT,"GT,"GT$"LR$"LR$"LS$"LS$"LS)!FR)!FR)!FR)!FR)!FR
!!!!!!!!I"dXJ"AM#$HA#$HA#$HA#$HA*!53!!:>&"=6!"LM*"-9$"4?/")85"984"$(!!!!!!!!!!!!!!!!!!!!$"GT$"GT$"GT$"GT$"GT!"LR!"LR!"LS!"LS!"LS!!FR
!!FR!!FR!!FR!!FR!!!!!!!!J"cKJ"AL#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA7"*23"?=""89<"c_8!6>5"6?%"CB$!DC+!)+!"MM!"MM!"MM!"MM""LT""LT""LU""LU#$HA#$HA/"1;0"1;,"351"35."250"25,"9>)"9>-"42
*"2.1"---"67-"52/"321"-.."210"12-"8,5"//2"//5"0.1"0.1"640"644"//7"//."9/6".-4"/+3"+(1"3.3"+(1"3.4"((8!*+)"?;#$HA#$HA:"5B'!HH'!H:4!($
!!H:!!HH!"5B!"GM!!NN!!NN!!NN("GL#"LM!!NN!"LM""M>!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN
!!NN#"LM#"LM!"LM!"LM#$HA#$HA%"==/"==*"==%";>."==#"==("==/";>,"AA$"GI""AA$"GI/"/./"22."32#$HA#$HA#$HA#$HA#$HA#"EJ""LY#"8;-"=G#"EJ""LY
#"8;-"=G#"EJ""LY#"8;-"=G!!MM!!MM!!MM!!MM!!MM!!<;4"::3!;;!!=:!!=L"!L=1"=L!"L=#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!M7!!MM
!!MM!!MM!!MM!!MM!!MM!!BC!!BC!"BC!"BC,!BC,!BC,"BC,"BC!"18,"71,!71="18!!CL!!MC+!CL!"MC!!7@7!7@,"70>"08,!70!"08#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MC+!CM!"MC!!CM,"81!"18+!81="18,!BC+"CB!"BC!!CB'"^P(":A!"ML!!MM!!MM"!LM!!MM!!LM!!MM!!MM!!ML!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!ML!!MM!!LM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!ML#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA0".90".9+"9.0".90".90".90".90".90".90".90".90".9
0".9!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM0"-,0",80",80",80",8?",0?",0$",0"",0$"8,$"8,$"8,1"8,1"8,1"8,0",A0",A0",A0".@0".@
0".@0",A0",A0",A0".@0".@0".@0",80",80",81"*01"*01"071"071"071"07."/7."/7."/7."/71!3>3!3>1"-91"-=1"-=1"-=1"-91"-=1"-=1"-=,!4A/!4A-!4A
.!4A#$HA#$HA#$HA#$HA#$HA#$HA*";B*";B#$HA#$HA3"**3"**3"**3"**3"**3"**3"**3"**,!;s(!;s,!;i(!:i%#GE+"52+"52+"52+"52#$HA#$HA#$HA#$HA!"TH
!"LA("QI&"OI/"65>"04!"044"04+"041"37+"37;"37!"37!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!N{!!!!!!Qg!"Iu!!N{!!!!!!Qf%"Ju#$HA#$HA#$HA,!CC
6!8B!!NN8!3=+"D=!"?M!"GK!"G@)"+-!7&"$"ED*+&:$"<=)"Fi)"Fi)"Fi)"Fi)"Fi,!C`,!C`,!C`,!C`,!C`#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA+"9=!"CM!"GK!"D@)"+-$"ED#$HA#$HA#$HA#$HA#$HA1"9?#"9?&%?{&4?l("=<*"=<,"52."53+"8?
-"8?."/33"/3/"090"09+"86,"86*";B*";B'"JK""JK#$HA#$HA#$HA!!CC!!8B!!NN%!3=!"D=0"?M("GK("G@<"+-!!!!'"ED@,&90"<=,"9=,"CM("GK+"D@<"+-'"ED
!!!!!"Fi!"Fi!"Fi!"Fi!"Fi!!C`!!C`!!C`!!C`!!C`4"8W#"8W#"IB!"?s/"?s#"IP&">>)"66""KO!!K^!"Mq!"Mp!"Mq!"Mp!"Mj!"Mi!"Mj!"Mi!!!!!!!!!!!!!!!!
'"BJ!!!!!!!!!!!!'"CH'"GB'"BA'"CH!!!!!!!!!!!!!!!!&!BJ!!!!!!!!!!!!%!CH!!GB&!BA%!CH#$HA#"Nc#"Mc""OH""OH!"OS#"OS7"11!!3<."OQ."OR."JJ#"IF
!!!!!!!!!"Mq!"Mq!"Mq!"Mq+!=;'!=;#"Jn#"Jn("@;8"Ym8'Te8"Th*"Ym/'Te/"Th3")03")0#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA&"B)#"I)
%"D)""I)("?4)"=)!!MM$"G)$"E)!!MM!!MM-"77'"C7,"75*"86+";1#$HA#$HA#$HA/"0)("A)/"3),"Ca,"Ca,"Ca-"Bh!!Nm!!Nm!!Nm!!Nm!!Mg!!Mg!!Mg!!Mg!"B_
!"B_!"B_!"Bf!"Nl!"Nl!"Nl!"Nl""Mg""Mg""Mg""Mg!!Nc!!Nc!!Nc$!Kc!!Nm!!Nm!!Nm!!Nm!"B^!"B^!"B^!"B^!!Nc!!Nc!!Nc!!Kc!!Nm!!Nm!!Nm!!Nm-"B^-"B^
-"B^-"B^,":q,$;9,$;9,$;9,$;8,$;9,$;9,$;9,$;9,$;9,$;9,$;9,$;9&"?D(";8%!OM'"VR+"::-.=9%.=9#$HA#$HA#$HA#$HA#$HA:"5B'!HH'!H:4!($!!H:!!HH
!"5B!"GM!!NN!!NN!!NN("GL#"LM!!NN!"LM""M>!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN#"LM
#"LM!"LM!"LM#$HA#$HA#$HA#$HA!!N_!!Nc!"FP!!@F!!N_!!Nc)"FP/!@F""IY!"MN""MM%"IZ#$HA#$HA#$HA#$HA#";p"";p"!;s#!;s!">}!">}*"+@+"+@!">{!">{
"!;s#!;s!">}!">}#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!f|!!f|!!f|!!f|!!f|7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e
7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e7!7e!!MR!!MR!!LR!!MR&"MU&"MU&"MU&"MU!!SL!!SL!!SL!!SL!!MM!!MM!!MM!!MM8!f|8!f|8!f|8!f|8!f|!!7e
!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!7e!!MR!!MR!!LR!!MR&"MU&"MU&"MU&"MU%!SL
%!SL%!SL%!SL!!MM!!MM!!MM!!MM5+$'1"-*+"84)";2%"C9("<4+":5'"@:'"@9&"A=#$HA#$HA#$HA)"FB!"NU#$HA#$HA!"9@!"FE!"NR#$HA#$HA6"9@#$HA#$HA#$HA
#$HA#$HA#$HA!"Mn""L^#"Jk#"Ja""Jb#$HA#$HA-"3G'!6G'!CJ-"58-"58!"Dz!!!!!"Dz!!!!1"/1#$HAF")00!?K$!KL"!MA.!4+!!MA!!KM!!?K!")0!!?N!!?N!!?N
!!NN!!NN!!NN!"7?!"7?!"7?!"@H!"@H!"@H!"')!":D+":K5":DG"(*/"@H/"@H/"@H8"7?8"7?8"7?0"?M0"?M0"?M"!MN"!MN"!MN!!NN!!NN!!NN'!HN!!NN!!HN!!!!
!!!!!!!!."4-("30("30."3</"4<)!;6(!GF:"54!!SN!!NI!">:!"*+-!/.1",+1",+'",,=",,2"*,1"-'."5))"?-$"F0""Kc!"Mk!"Mn""Kz!!!!#$HA#$HA#$HA#$HA
#$HA!!!!."5))"?-$"F0""Kc!"Mk!"Mn""Kz!!!!#$HA#$HA#$HA#$HA#$HA/"9:'"9:(">:)">:/"5>+"7>&"?;*"?;'"F=#!IG!"SG.!IL+"F=&!IG$"SG!!IL0"//1"//
="*)5")*-"/+3"/+'"128"12."6<,"6<-"62-"62#";p%";p%"EA,":A."4/'"D=#!CI!"@@#"JD("GJ'!GC!!>A-"AD!"@B!!MA!"MA!!CM.!@M+!6/-"61="16!"15#!K7
7!7J0".(!"+1!"ME!!BM!!MC+!CM""L9!!M85!9M!!7K4!13#!L;7"8D)"FB!!NN!!NE!"46-"62!"MD!!UM#$HA'!A>6"98&"IE*"@>!!NG+!45!"84!!PM#$HA)"FC'!@8
1">B!!NN!!SI!"US!!Ud!!TP!!H;"!MN!!NL#$HA,!35'!HB!!NI&!D90!?IE"**/"@E*"?6!!NN!"IH!!NO!"HN!"33!!!!7!7N6!9+8!/O7"""!!MM'"?7-"51-"AA!"AA
&!GF$"GF1">=!">=*"<5,":5#";p#";p!!!!"";p"";p-"3<&!FE)!FE4";B)"FL#"LJ&"G6'"?:!"GG!">@!"A?'!D<,"7@!!NN!!NN!"NL!!NN!!KN!!}w#$HA#$HA#$HA
+"DD&!BH!"ED)"BH+"<=/"83,"74*"73,!89(!GC%!JG7"8A$"KF*"EJ%"G<!!NN!!NN!"NM""F:!"CI!!NM"!LN!"FB&"/<!"JF#!CC*":1!!}{#$HA-!@A2!=M""ON""K=
!"ML$";4#"/4!"FK&!G>!!NL#$HA!!BL!!=G!!5?#$HA,":5.!@@!!@@!!9>5!9>#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA5"))0".0*"631"00*"76+";:)"57)"9>
%"@E1"57-"9>*"@E2"45,";;#"KP("77(";;!"KP7"002"5:'"@<("00("5:("@<7"002"5:'"@<("00("5:("@<7"002"5:'"@<("00("5:("@<7"002"5:'"@<("00("5:
("@<0"00)">>,"9;!!D9/"00)"338"33*"BC*"BC0"<<("<<-"79+"79-"446"441";9(";90"<<("<<!!JF!!JF!!JF*">A0"*4/"::2"-32"-32"-0#$HA3"*0!+0*!"3*
!"3*!"3*!"3/!"3=!"6<&#NM'"MM+!B@+!DD1"AG!"OM!"LL!"EJ"!LJ"!MM'"IL9"7A#!NO"!NO""=M"!LJ!!MM#!IQ1"EB-"BB2"=A"!LJ!!MM""IL!"8A!!NO"!NO3"=M
*"FG&"QI%"QI'"QO1"CF5"=@$"NO!!HK5"=@$"NO!!HK7"=>'"LO"!HJ#!FG!"QI!"QI"!QO#"CE""=@!"NO'!HK""=@!"NO'!HK'!HJ#"LO""=>4"98$"IJ$"IJ#"FG$"88
#"IJ#"IJ'"FG"!LL"!MM."AI%"AA!"EE!"<D0"CD"!QQ"!PP"!ML"!MM/"@I%"AA!"EE!"=E.!@D"!MM"!MM."AI%"AA#"PE!!JP!"CH"!LL"!MM-"ES!"KE!"EE!":D'"KJ
"!PP"!ML"!LL"!MM+!EN!"DD!"CC!":B.!@A"!MC"!MM"!MM6"9A-"77!"CC!"LK!"GL!"@F"!LL!!MM!"AI*"AA*"EE3"<D!"CD!!QQ#!OP"!LL!!MM!"@I*"AA*"EE2"=D
"!AD!!NN"!MM!"AJ*"AA!"PE%!IP-"BI"!LL!!MM$"ER/"KE*"EE5":D!"KI!!PP$!MM"!LK"!MM"!EN-"CC,"CC5":C"!@@!!MB!!MM!!MM!"9A,"77,"CC""MJ("GL/"@F
#$HA#$HA#$HA#$HA#$HA#$HA#$HA6!8@!!7@!"M>2!<L!!M;!"<FE")-2!*'3")'!")+0">=."@=0!><1!==!">=!"<=!!<;!!==!!ML!!ML!!ML!!ML-"21+"IH%!CC-"<E
-"6/,"573";5&"=G*"21!"IH)!CC)"<E-"6/&";51"=G-"751"*-6"&&/"3*1"/-)!71%"J<$!AH*!EJ@!/8(!DN#!LA$"KB,"83!!N:'"=2!"HC!!N=$!BN!!59!!KM$"J?
!"G?$!B4!!NH/!8N!"N3!"NE-!?K!!KH$!KC%!6N!"NG!!M7%!<M!"N8!"?L#!F?+!DJ"!LJ"!MM'"IL#!NO"!NO'"QO1"CF"!HJ'"LO7"=>"!ML"!MM/"@I%"AA!"EE!"=E
$!MM$!MM0"AI%"AA#"PE"!LL"!MM+!EN!"DD!"CC"!MM"!MM!"CC"!LJ!!MM""IL!!NO"!NO"!QO#"CE'!HJ#"LO""=>$!LL#!MM#"@I,"AA,"EE#!NN#!NN#"AJ,"AA#"PE
"!LK!!MM"!EN-"CC,"CC!!MM!!MM,"CC"!LJ"!MM'"IL#!NO#!NO""=M&"QI'"QO1"CF"!HJ'"LO7"=>%"QI$!ML$!MM1"@I%"AA!"EE$!MM$!MM0"AI%"AA#"PE"!LL"!MM
+!EN!"DD!"CC"!MM"!MM6"9A!"CC"!LJ!!MM""IL!!NO"!NO3"=M"!QO#"CE'!HJ#"LO""=>$!LL#!MM#"@I,"AA,"EE#!NN#!NN#"AI,"AA#!PE"!LK!!MM"!EN-"CC,"CC
!!MM!!MM!"9A,"CC,"=<'"<=&"=<,"<=*"AB&"BB$"BB+"BB;!4U&!HQ!!Ol$"KY%"?K5"9l7"5g!!MP!!MT!!MY!!Md!!Md!!Md!!;:3",-@!(;5":-!"E)0"*?+!?M!"II
+!CR!"NO)"@N,"HH(!DS*"NO4!;:1",-(!(;!":-*"E)6"*?'!>6&"IF/"B?;"46,">=!"640"001"00$!La&!SW"!QU&!La,!SW'!QU$!Lb&!SW"!QU%!Lb,!SW&!QU+!@I
%"CG&!EG%!@I("CG%!EG+!@I%"CG&!EG%!@I("CG&!EG!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MK!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MK!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MK!!MM*"@D#"IF("CI'"BE*"<>%"DB)"=>'">=*"=>+">=5!:94!;:3";8
7"79""68"!<9""9:!!9=!!>T)!4J!!!!)!=M)!=X(!>X!!HF&!HF%"D>&"D>5".22".2)"75%"D>&"D>*"8++"8,+"91#"D5*!:='":=/"3C1"2D."88-"::)"88("::2!:k
#!:k!!!!!!!!<!2<#!2<,!B<#!B<7!7<#!7<!!!!!!!!3!41-!BA<"36)"F?!!NN!!;F!"=1!"DE-"69#$HA)!41!!BA!"36!"F?!!NN4!;F2"=1+"DE-"692!41+!D?:"57
*"EA!!NN!!;E!";0!"CE+"99#$HA*!41!!D?!"57!"EA!!NN4!;E4";0,"CE,"99!"9l#"5g5"Fr!"Ht.!>E,!=O!!MN5!3>6!2>/";E0!8>%!=E'!=O"!MN(!3>(!2>&";E
(!8>$":N?">o2"7<."?d*"EZ*"AW(!BE*!DX,!Bz1":N>">k*"7<#"?d&"EZ%"AW*"BE!!Bz&"DW)"7@2!7@#"I?."47."473%55%%55-";9%">3-">3(!+7)"C=6"0--"0-
/"504"50&"eH$"eH2!,I2!,I)"FG)"FI2"'6!"FG!"FI6"'6B!-M!!-M=!1V"!1V6!.U,!.U7!-E3".1/".1!!!!!!!!!!!!!!!!3"()!"QR!"QR!"QR!"QR)"QR)"QR)"QR
)"QR,"30%!ID!!ID*!DI!!DI-!;L""47%"5:"!6<!!6<#!;=#!;=#"GF!!B`&"IJ("IL!!!!!!!!!!!!!!!!!!!!!!!!!!Iw!!!!!!!!!!!!!"MM!"MM!"MM!!22!!22!!22
!!22!!22!!223!3E3!3E3!3E!!3E!!3E!!3E!1""!!GJ!!HK!!IJ!!HE!!HE!!HE!!HE!!HE!1""!!GJ!!HK!!IJ!!HE!!HE!!HE!!HE!!HEL!""21<4&!HK%!IJ!!3E&!HE
&!HE&!HE&!HEL1""'!GJ&!HK%!IJ&!HE&!HE&!HE&!HE&!HE.!?7"!?7("XZ&"XZ&!NM!!NM(!OP$!OP0",,1")*1"++:"*+:"&')"+55"22("22("N=!"N@!"PA#!LA!!FC
)!;</".-2"+-2"+-2"+-2"+-."7=4"0:4"0:4"0:4".84".84".8!!AH!!CG!!HA!!GC("?>#"KK""KK""KK#"KK-"5C("5C/!3P,!:7#$HA'"741"74-"74+"74'"741"74
-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74
+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74#"KK)"JJ
)"KK%"II""KK&"MI("LN""MI@";9+";90!,.3",.3!,.6",.0!,-3",.3!,.6",.0!,-3",.3!,.6",.0!,.3",.3!0>6",.0!,.3",.3!,.6",.0!,.3",.3!,.6",.5".2
,".25".2,".2,".25".25".2,".25".2,".24"EF-"EF6"CD-"CD!!9I!!?H!!DC/&9;!!H;!!IJ!!HH!!CD!!@@!!;;!!:9!!A?!!ED!!IG!!IH6!9:0!?A+!DE(!GI'!HI
!#gg!!ld"#o^!#wW!#zR""ge!!!!"#^Y""WT""RP""hg!!pl"#to""ww""yz7#gh3!lp/BLR'#ww$#zy1"-'."5))"?-$"F0""Kc!"Mk!"Mn""Kz!!!!%!F|%!F|%!F|%!F|
%!F|#$HA#$HA#$HA#$HA#$HA1"-'."5))"?-$"F0""Kc!"Mk!"Mn""Kz!!!!%!F|%!F|%!F|%!F|1w-'#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!6"CD-"CD1"7@+"6<,"0.'"',!"BA1",3#$HA'"B-!!MM%"F-*":*$"G(+";*&"C-%"D**"<-(">*'"A<*"7-%"C-("A9*";+)";-#"G-+"9*("=<*"8*
%"C-'"A<-"5**";*%"F7%"F7("A9$"E-+"7*!"L*("@9#"I*)";9+"=*'"@9%"E*%"C*%"B-)"<*+";*'">+$"G-%"D-#"H*(">7)"<+$"H**";-%"D*#$HA#$HA#$HA#$HA
,"68."38,"78!!MM!!MM!!MM!!MM!!MM!!MM'"A)("C+)"=5."3)%"E5,"75*";5+"8A,"8A&"C+'"@4)":8!!MM!!JF!!JF!!5D!!@@!!L9!!F<!!6C!!BA!!J3!!E<!!B<
!!C=!!C=!!AD!!QE!!HU!!DN!!FA!!JF!!JF!!JF!!JF!!JF%"Dm!!JF!!5D!!@@!!L9!!F<!!6C!!BA!!J3!!E<!!B<!!C=!!C=!!AD!!QE!!HU!!DN!!FA&"Dm0"8:."3E
-"5g%"EW-"3N!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!Ox)!@N"!Lk!!Tz!!!!.!3J.!3J+!;L,!8G.&2>!!M=/"3K/"/I2'.A'!BM*'7A*!:L%!=K*!6F,&6C-!4G."0J+!:I(!AK
+!:M*!9I0&/B,!8J"!KL/!0M.$3E.#0J"!_C)!=J1$0G.$1D/!8H'!FJ)2>.-!8I,!9J'!@A!!!!1!:L!!MI(!AH%!DK(!RE/!1J/".J$!QM!!EI.!2J#!vJ/%1D!%tC-&<B
!!OJ.!XG!!LI!!!!!!!!,"7Q-!5P1(0>-#6F)!=I!!je-!5Q,!6P!!MY!$MA!!MF%!MS!!MH!!MB!!MS!!KA!!MS)!ML%&C?'&C?-35),.74),=9&.D2#%H?%"EE#!GF$"EE
(*=:-06,$!GH001/&!DG(!?L#$HA#$HA!!TK!!QG!!TK#!=I*!6L!!QD"*I9"'L7"!LM!!UL#!II&!EI(!EJ&!EM$!MP"!L~#$HA!!MP!!LM!!M~!!M?!!MM!!MM!!MM!!MM
!!MM!!MM#$HA#$HA#$HA!!Q`!!Q`!!QD!!QE!!Q`!!Q`!!QD!!QE!!M=!!LC3%M=!!MQ"!KC#$HA!!MQ!!MN#$HA#$HAP"9`<"9`;"N`#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA!!LY!!MY#"NY#"MY!!MD!!MD!!QD"!PD!"MY"!M`!"OB!!PD""NZ#"OY!"OB!!PC!!Qc!!Qc!!QD!!QF!!Qc
!!Qc!!QD!!QF,"BT-"AT""BS""BR!!!!!!!!!!!!!!!!!!!!!!!!!"BT!"AT,"BS,"BR!"9S!"9S!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM6"8Q
6"8Q!"MT!"MQ!!!!!!!!!!!!!!!!!!!!!!!!/"-s/"-t""@W""@W-"AU-"AU!!@X!!@X-"AW-"AW#$HA#$HA#$HA!!MM,"Bk,"Bk!"Ak!"Ak-"@j-"@j""@k""@k!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!5"9O5"9O!"9N!"9N!"9f!"9f4":e4":e!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!">T!">T0">S0">S!">k!">k0">k0">k!!!!!!!!!!!!
!!!!!"MX!"MX!"OB!"OB"!MY"!MY"!NB"!NB$!GJ#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA-"UM!"Mn4"'3!!!!!!!!!!!!!!9R!"791"-}#$HA."Qd."Qd."Qd
."Qd."Qd."Qd."Qd."Qd."Qd#$HA+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf#$HA*"Ye*"Ye*"Ye*"Ye*"Ye*"Ye*"Ye*"Ye*"Ye#$HA*"Ta*"Ta*"Ta*"Ta*"Ta*"Ta
*"Ta*"Ta*"Ta#$HA("SL("T^("^Z)"YU,"MZ("=2."Vb/"Vb!!!!!!!!!!!!("Ty%"EE%"ED$"GG%"ED$"?<%"><0":C("C@%">:&"C90":9("98$"=G$"G<'"DG%"E>!!!!
!!!!!!!!!!!!&"CK&"DL$"II%"KL+"66,"46+!67#$HA%"C?$"FC"!KG*">A+(67,(68#$HA#$HA#$HA#$HA+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74
+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74-"74#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA""@H,"46$-()!"/>!!4I!!@H#!NK/!@F!!?F&!@>%!FF
!!JJ%!JJ!!NN%!JJ!!JJ!!NN!!NN!!NN7"8C!"9D("GC!"HC,"CH!"CI'"CE!!@H!!?H""?G!!@I%!FF,"CF!"AE%"EE'!CK#!LH0"?J!!MI!!NN#"LH!"?K!"LF'"@I"!JH
,"CL!"?B#"DI!"LW!"=N!!?Y!!@O!!Nt$"Kp!"Nb!"Ah!!Md"!GK0"?H&"FF!"7D!!Rh!!HK0"?I&"FF!"6D!!52>!52#"849"84$!<>4!<>!!>?,!>?#"BF/"BF)!GD"!GD
5"Fr!"Ht!"Nf!"Is&"Iq!!NN$!Lw!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA""Uc!"Uc$"9E3"9E;"4@&"4@!!AE!!AE("AE)"AE
%)2.$'43&&04$'218)2.7'439&049'21#$HA#$HA1"=u!!!!!!!!!!!!!!!!!!!!!!!!'!GD!!ML!!ML*!C6!!ML!!ML#!D5!!MF0"3E("@E("@E!!!!!!L~!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"29."29"!?^"!?^"!?^&!?^&!?^&!?^
#!9;,!9;%!^Z!!!!"!L~#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA,"46!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA
#$HA#$HA#$HA#$HA#$HA!!!!!!!!#$HA#$HA#$HA#$HA,"46!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"ML!"MM!"ML!!P^#!LU!"MX!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB!"ML!"MM""ML!"NL!"ML!"NM
!"MM!"NL!"NL!!P^#!LU!!MY!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB!"ML!"ML!"NM!"MM!"NL!"NL!!P^#!LU!"MX!!LU!!OC$"LC!!OB""HA
!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!JF'"?A("?B#"JZ#"IW8"5H#"3D:"3E""3E9"4l#"4l9"4l""4l&"Fm#"Fm&"Fn#"Fn
&"DU*"<Q%"Fn1".20"/70"/4!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!
!!!!!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!KN!!NN!!NN!!NN!!NN!!NN!!NN!!NN
!!NN!!NN#!LN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN"!MN!!NN!!NM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"LL3";O"!<M!!Me2"<h"!<f!!!!!!!!!!!!)!(;)!(O)!(z!!!!!!!!!!KL4":M!";N("(;!!Ld3!;d!";e)"(O!!!!!!!!!!!!)"(z!"=^1"<Z!"=r1"<s
!!!!!!!!1"<F!"=F!!!!!!!!+"Bq!"Bq+"BF!"DF!!!!!!!!+"Bq!"Bq+"BZ!"BZ!!!!!!!!!!!!!!!!!!!!!!!!!!AA!!!!!!!!0!@@!!!!!!!!!!!!!!!!."4I."4J/"2H
/"2H,"7y,"8y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"2:/"2:!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"C~-"A{-"57-"570"/60"/>."17."170"/I0"/I."26*";;
*";;*";;/"013")0*";=*"<=."46/"///"0/,"39,"49#$HA1",,!"Fh)"GL+"Eh!"HM!!!!)"Gs!!!!!"It!!!!!!!!!!!!!!!!!!!!."A~!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!2">w!!!!,"Dx!!!!!!!!!!!!!"@w!!!!!"Ew!!!!!!!!!!!!3";y!!!!5"9y!!!!!!!!!!!!!"=y!!!!!"<y!!!!!!!!!!!!4":y!!!!3":x!!!!!!!!!!!!
!"=y!!!!!"<y!!!!!!!!!!!!3";y!!!!7"9y!!!!!!!!!!!!!"=z!!!!!!!!!!!!!!!!3";w3";w!!!!5"9w!!!!!!!!!!!!!";w!!!!!";w!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"H@'!_H""rF)":4("aF)"XD5"RE+"e>'"92-"30)"50-"20+"93+"dC,"XB
(";4*"921"OB6"JE-"XA2"TF-"Z<#$HA+"e=3"ZA)"jG)"jH/"42,"713"ZF&"lC."71."85,"90-"9.)"hJ3"TE0"42."_I-"bC-"90+"=70"1,."42)!@A+!=M!!ZI!!^K
"!RM!!OM!!PM(!RM%!FI!!fJ/!3J-"7C!!m@"!JL#!JL(!;J(!=K,!;J"!TK!!TH-!5L!!KK%!GK!!OK(!<L+!6L"!GL"!LL&!AL!!LL#!KM!!KM!!XH!!sG!!YC!!GM.#6H
,!8M!!SM-!3K(!=K"!JJ#!OJ(!=J%!QI&!CK(!9M.!5M,!6L,!3I+!7I+!7I*!9I!!HL&!>M!!fM.!2L$!XK(!DK.!5I0!/F0!1M,!6L!!dM!!dM!!dM"!cM!!pI"!qJ"!qI
"!rJ&!?L"!oK"!cJ!!`K!!YG!!_I,!1L"!JK!!QM)!:F(!;F*!<E)!;F!!!!0"/H(!>M(!>M(!>M(!>M(!>M(!>M(!>M(!>M#$HA#$HA#$HA#$HA#$HA#$HA0"/60"/6-"69
,"69-"79+"79$"=@."=@&"EI$"EI'"BI&"BI'"DI$"DI'"8@0"8@#$HA#$HA#$HA#$HA)!<O+!:S1!.Q-!4S)!9T#$HA#$HA#$HA#$HA#$HA!!^S!!QS!!MW,!5Q*!<S*!:U
!!dK"!EY!#^?!!QV&!PW-!5P!!jW!!kH!!MT!!M`!!d_!!WN"!PB%!^W!!X^!!^M"!L>!!xC!!_Q!!WN1"-G/"0F/"/G."1F!!MB$!EI%!FH(!>M*!<L#!KH(!?M#!GI*!:J
'!;I."5J&!BL(!>O"!KM&!GH"!KB'!8J!$M7'!?M!)L7!!od@!op#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA*"AA$"AA'"A9'"A9("A8&"A8!!QA!!QA#"B>
*"B>+"2,+"2,""D@)"D@""DA)"DA""BB+"BB("255"25)"86."86&!C:&!C:$"GK$"GK*"=H("=H'"DH$"DH(">D)">D$">@-">@$"=B."=B$"=B."=B#";=1";=#$HA#$HA
-"5--"5--"5--"5-#$HA#$HA&":</":<.";=&";=#$HA#$HA&"257"25&"257"25$"AJ*"AJ&"CI&"CI("AB&"AB&"D?%"D?'"BI&"BI'"DI$"DI'"BI#$HA3"1;+"1;/"1-
/"1-2",11",12",41",4+"&(>"&(#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA."32."32#$HA#$HA!!MM!!MM."011"01#$HA#$HA#$HA#$HA#$HA#$HA#$HA)"0A
&"UN$!OP,"9>-"99,"87+":;,"870"11/"34/"220"11/"2./"25!!IM"!<5!"@<(!ZY&!KL"!VJ!!UV!!LR!!CB!!=>9!IM-!<5.!@<D!ZY5!KLA!VJE!UV6!LR*!CB1!=>
!!FC6!FC!!!!4":y!!!!5"9y!!!!!!!!!!!!!"=y!!!!!";y!!PS!!Qc!!QF!!NR!!PR!"OF!!Qc!!OR!"OT!"OT!"QS!"OU!!Oh!!QN!"QZ!"PN!!PS!!Qc!!QE!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!#$HA!!QR!!Qc!!SG!"PP!"PS!"OJ!"NY!"NN!"NS!"QQ!"QS!"OO!!Qd!!NH!"PQ!"PP!!QR!!O`!!OE!"QY!"OR#$HA#$HA#$HA
/"::&"::!!MM!"LL!"Ld!!!!!!!!!!!!!!!!!!!!3";N4":e!!!!!!;N!";e!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!"ML!!MM!!MM!!MM!"ML!!MM!!MM!!MM!!MM
!!MM""LL!"Ld!!!!!!!!!!!!!!!!!!!!("(;("(O("(z3";N3";d!!!!!";N!";e!!!!#%G=*":F$$G<(!Ff!!LV")K4"!HV'!KB#!DS'!@I#!KF!*M3#!H<(!EO!$K;"!EK
#!IN,"98,"98)">4#"E2/"26."47."47,"6?,"6?,"6?)"<@)"<@)"<@'"A1%"?C#"FD,"62/"26."87."87."87/"26&">=&">=!!JF&">=0"350"35+"71-"IC+"99'"89
'"89#$HA'"554"<=,"80#"G_&"CG,"B?$"H=."47#$HA#$HA-"<6,":;!"eG#"IE)"==&"hE/"O7)!_@,!U<!"LDM"H5*"AB."56*":?-"/-*">C#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA*"98*"98(">4'"A1."26-"47-"47,"6?,"6?,"6?*"<@*"<@*"<@'"A1+"?C&"FD-"62."26)"87)"87)"87."26+">=
+">=#$HA+">=,"35,"45-"71%"IC+"990"890"89#$HA/"55+"<=,"80%"G_&"CG-"BD#"H=-"47#$HA#$HA2"<6)":;8"eG#"IE)"==0"hE="O76!_@:!U<""LDB"H5$"AB
."56+":?2"14'">C#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA/"9$("9:3"12."9:3"*,3"*,#$HA!!!!!!!!!!!!!!!!!!!!!!!!!"`q)"_r!!!!!!!!!!!!!!!!#"dw
*"cv!"fs!"gp'!BO&"M:!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF-"32-"32.!0N,!9K(">E'"FD)"@H!"FI!!76
"!57""64!!77!!76#"22+">?*">?)";;*"<<&"CW&"DW&"CZ&"DZ-"8+-"62+"7S)"8K%"Ee#"IS."94."33-"48&"C5."5E*"fl!!!!*"fm,"gm+"7g+"7g0!>^!!>Z(!Fg
!!Gg)!Ee!!Ee'!Gm!!Gm!!!!!"Md!"LL!!!!!":d!":M!!!!!!!!4":d4":N!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!!!!!!!""LM""Ld!!!!(!(;(!(O(!(z3!:M3!:d!!!!!":M!":d!!!!!!!!!!!!""LL""Ld!!!!!":M!":d!!!!
3":M3":d!!!!!!!!!!!!(!(;(!(O(!(z""MM#"MN#"MM""MN,"LM,"LM""MM#"MN#"MM""MN,"LM,"LM%"IB'"GA!"ML!"MX!"OB!"NN!"MN!"LB!"NY!"NN!"NM!"QP!"MM
!"NO!"MY!!NH!"NV!"NL""MK!!Q`!!QG!"NO)"@G*"@G""PL#"Oa!"LE!!QQ!!OP!"QG!!Qc!"ON!"PM!"QQ!"QP!"OP!!Qf!!QN!"QT!"QS!"PS!"Qc&"LE!"PR*";;,"9D
*"8A+"><)";<."7?+"><+";<!"PQ!"QL""PL!"PR!"QP!"QP!"QQ""PK!!NL!"MV!!MM!!JF!"ML!"ML!"MM!"MM!"ML""ML!!P^#!LU!"LX!!LU!!OC$"LC!!OB""HA!"NX
"!KU!!NN%"MF!!MN!!QO!"MB""IB!"ML!"ML!"MM!"MM!"ML""ML!!P^#!LU!"LX!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB*"fl!!!!*"fl!!!!
!"ML!"ML!"MM!"MM!"ML""ML!!P^#!LU!"LX!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB&"BD%"CC"!LM!!Md!!!!4!:M3!;d!!!!!!:M!!:d!!!!
(!(;(!(O(!(z!!MM!!Md!!!!4!:M4!:d!!!!3!(;3!(O3!(z!!:M!!:d!!!!4!:M4!:d!!!!!!:M!!:d!!!!!!MM!!Md!!!!3!(;3!(O3!(z0"yy<"yy/"yyA"yy!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!3!(;3!(O3"(z3!:M4!:d!!!!!!:M!!:d!!!!!!MM!!Md!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM"!LM!!ef"!ef!!ef"!ef!!MM!!LM!!ef"!ef!!ef"!ef!!LM!!LM""MM#"MN#"MM""MN!!!!!!!!!!<U!!!!2!<U!!MC!!<C2!<C2!+2!!!!
!!<H2!<H!!!!!!!!!!!!2!+|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"bd#"bd#"bd#"bd#"bd#"bd#"bd#"bd!!!!!")|
!!!!2"'{!!!!7"(z!!!!E")}!!!!!!*{!!!!5"'y!!!!8"'|!!!!F!*|!!!!!!(z!!!!8"$u!!!!5"&x!!!!H!(z""MM#"MN#"MM""MN""MM#"MN#"MM""MN""MM#"MN#"MM
""MN*"OO!!MQ!"QP!"NT!"NO!"NX#$HA!!!!!"Mq!"MF!!!!!"Mq!"MZ!!!!,"7i,"7<!!!!,"7i,"7R!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MQ!!MQ!!MQ!!MQ
!!MQ!!MQ!!MQ!!MQ#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"Gl'"Gm#"JY#"Ma""JU#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#!Ht#!Ht#"Ht#"Ht#"Ht
#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht!!MP!!MV%!Ei$"Gg#!HS#!IS#!HQ$!FQ'!@Q%!DP$"Gs$"Gs$"Gs$"Gs#"Kg!"Oe""QW!"Pj""QW!"Pj""QW!"Pj""QW!"Pj#"QY!"Ni
#"QY!"Ni#"QY!"Ni#"QY!"Ni"";O#"LY!!!!!!!!!!!!!!!!!!!!!!=^)!=Y$"Sj!!!!!"Sh!!!!0!>>!!!!!!!!("FK'"GK'"GK*"C@*"C@*"CA#"HL#"HL#"HL,"75!!r^
!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^""KY#"HA#"HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!"!6Z#$HA<"36)"F?#$HA#$HA#$HA
!"DE-"69#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA1(-*1)-*,#51+"84%"C9!!!!!!!!+":5!!!!!!!!
!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA%"D<?"HY?"HYE"BYD"CY4"HY4"HY4"BY4"CY'"DAE"@C3"@CA"FN0"HOB"F:/"G;C"BA3"BA""K6""K6+">7&">72"--
0"--0!2--!2-2"9/%"9/7!/E#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM#$HA!!MM#$HA!!MM#$HA!!MM!!MM#$HA!!MM!!MM!!MM#$HA!!MM#$HA!!MM#$HA!!MM!!MM
#$HA!!MM!!MM!!MM#$HA!!MM#$HA!!MM#$HA#$HA#$HA!!MM#$HA!!MM#$HA!!MM!!MM!!MM!!MM!!MM!!MM#$HA$"@>0"53-#.+&"50""C;'"?=#"?=/"1.1".+2",+,#43
/"3/+#54#"@>$";5-#/+("<;($E9%">>!!;f!!!!!!!!!!!!!!!!!!!!!!!!""PL#"Oa!!LG!!QQ!!OP!"QG!!Qc!"ON!"PN!"QQ!"QP!"OP!!Qf!!QM!"QS!"QR!"PS!"Ob
&!LF!!QU!"Oe!!QM!!QZ!!Q`!!PX!!Qc!"MM!"NN!"OP!"MM!"OQ!!Qh#!LK!"QZ!"QQ!!TX!!Pc!!QG$"GK("BK!!!!!!!!!!!!!!!!!!MO!!Mf!!!!3!)=3!)Q3!)|3!;B
!!;B!!NN!!NN!!NN!!NN3!;O!!;O3!;f!!;f!!!!!!!!!!!!!!!!!!!!!!!!!!!!3!;~!!;~!!!!!!MO3!)=!!Mf3!)Q!!!!3!)|3!;H!!;G!!NN#$HA5"+/5"+/5"+/7"+/
8"+/7"+/'"Hq!">U7!/E(!/E=!-C%!-C3"/0-"/05"-0-"-0'"?;)"?;!":3"":3$"Lt!!!!$"Qx0"/7#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"ML!"MX!"OB!"NN!"MN!"LB!"NY!"NN!"NM!"ON!"MM!"NO""ML"!MY"!NB!!PN!!MY!!MD!!NP!!OR
!"LA!!P^!!PN!"PN!"PN!"PN!"ON!!PN""NY"!PD!"MK!"MX!"PE!!QT!"QT%"KB!!P`!"QT#"NK!"QN!"NQ!"QO#"NK#!O^$"MB!!Q`!"NM!!QD!!Q`"!PO!!QD!!QP!!QQ
!"OD!!Qa!"ON!"QO!"QQ!"ON!"PN!!QR!!QT!"QF!!Qc!"QS!"QS!"QS!"PT!"PR!!Qc!!QT!!QC!!Qc!!QT!!QF!"OM!"MY!"PB!!PQ!"NP!"LB!"OZ!!OM!"PM!"PO!"NN
!"ON!"PM"!Na!"PB#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!NN!!NN!!NN3!;O!!;O3!;f!!;f!!!!!!!!!!!!!!!!!!!!!!!!!!6v!!6v7"7t7"7t8"5;
5"8=""5<"":=("C:#"H?%"C:%"F>!!!!!!!!!!!!!!!!&"e~5"c~!!!!!!!!#$HA!!!!!!!!!"Lm!"On!!!!!!!!!!!!!!!!!!!!!!!!!!MO!!Mf!!!!3")=3")Q3")|I"KM
O$DDC":7I"22J#45G#DHI"=?D#NK?#HEC#MPH#E?G$=A&"KM+"FG;":7>#109"65,"EI3$;<&"OM0"IF("MR*"FA3"?D3!;E!!;E!!MM!!MM!!MM!!MM3!;O!!;O3!;f!!;f
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"6C,"5P,"5N,"5O,"5O,"6=,"461"741"741"741"741"741"741"741"741"741"741"741"741"741"741"741"74
1"+</",<!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""5l8"5l""4Z9"4Z#"Il#"Il#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
!!!!#!GM(">j!"Ka"!J.#"FH'">L#!IL'"8I!!!!*!9M("9L"!J."!J.*"8L"!J.#"ED#"FH#"ED!"|V("?K+"7?'"66#!GL#!HM&"A9("@G-!35+!77+!77+!77+!77+!77
+!77+!77+!77+!77+!77+!77+!77+!77+!77+!78+!773"**3"**&"CO.!10/!//0!-1)!@I.!102#)+*!69+!776"-))"@8#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!MO
!!Mf!!!!3!)<3!)P3!){/!?I!!;I""MM""MM""MM""MM3!;O!!;O3!;f#$HA8"e|!"f{("@G'"?K("=:%"E|!&EX)&EX!"Ht%"It-"3M-"3N!"di9"di'"q{R"qz""Ba*"Ca
)"CR#"BR!!!!!!!!!"fy7"fy#"I^&"Hl!"Hl#"H^!!!!!!!!!"FT)"ET#"ET("ET!"Kb#"Kb!"MQ3")?3";P!";R!"MP3")>3";Q!";V!!!!!!!!!!ML*!;.!!BD!!EB!!H>
!!BH!!DB!!BD!!BB!!B>!!?B!".6,!BD!!MM!!MM!"DA>"08)"EB,"BB,"BC+"CD)"EF("FB+"CA,"BB,"BB,"7:.!@A!!MM!!MM!"HB0!>B,!B>,!BB%!IB-!AI!"BG!"GH
!"JB!"BA!"AA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!&DX!&DX*&DX*&DX!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MP
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!7!Oq!!!!!!!!!"Hx!!!!!!!!!!!!!!!!!"Qz""PL!"PR!"QL!"PQ!"Qj!"Qk!"Qm!"Qi!"Qk!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!4")-+"89-"2A+"<?-"46/"334")-3")-/"337"110"66!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM)"=l("880#+)*"DF%"GE!!JF!!IF!"E=!"E=!!MM!!MM!!MM!!MM""KC,"64#"?=%"63.#.,,"57)"C>-"<=%"==!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!JF
!!!!*";g*"+,6"*+5"(*#$HA#$HA#$HA!!!!!!!!!!!!!!!!#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#!H`#!H`!!!!!!!!#$HA#$HA#$HA#$HA7!Ms7!Mr)"=l
)"=l!"Nl#$HA#$HA6"g~!"g~!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA""Kt!"Mn!"Mh!"Mf!"Mn!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA"!N}!"Oj!"O~""Nj0!^}&"Uk!!JF!!JF"!Zy,"Vk!"Oy!!!!+!Ei,!Rp!"Oz*!Qo
!!!!!!Fj!"Ou4!<_!"Hh0#;`!!K|!$?t!!Mx%!dl%!Kv("Vl!!JF#"HA!!!!!!!!!"Gl!!!!!!!!*"Fj!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"M|!"N`
!"N{""N`'!B1!!ME0!>L!!LF!!MM"'LG!!=K!'LG';A3!!!!&"Jm!!!!!"Jl%!KU&!IP$!LW&"IQ."GR+"RO3"JM2"GR*"RO*"JM)"FU)"PP-"WW9"FT0"OO;"WW!"Oy#"Mc
#"Mx!"Oc!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ab!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!1"U{!!!!!"Tq!!!!!!!!6"Pv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"Kv!!!!!"Op!"KP!!!!!!!!
6"PS!!!!!"H}!"Na!"O}?"ei-"N^!"Ig""P}("Hh#"Q~.!4,.!@A1!=A0!>>,!B;."@:!!KA!!MM!!MM!!MM!!MM*"DH!!MK!!MM!!MM!!MM!!MM&"HD!!HM!!MM!!MM!!MM
!!MM*"DA!!IH!!MM!!MM!!MM!!MM-"AG!"CH!"MI!"JL!"ME!"GJ'"E5!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0!>X!";Z!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"HA#"HA!!!!%!GM)!>M+!;M#$HA#$HA+"430"43*"4.1"4.#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"MF'"?3!"LG/!?K!!MM!!?K!!ME)!=1!!KE1"-<*"=8("=8$"<D/"<D*"@A%"@A2"-/0"-/*"A?*"53
4".-2"72*"D;'!C?,"@?/"/.0"/-1".+,"50."55."66,"@?/"<63"/,*"=;""E<,">>/"883"-+!"DF#"GE&"B?$"E@&"E@'"B?""KC-"74-"?=4"633"/--"68#"C>&"<=
-">>#$HA8"65'";A)"?-)"?-)"?-/"'3(!+7&":5#"L7(!F:4"''0"(5E"BH'"@=1"1)3"**3"**2",&3"**3"**3"**3"**3"**&"CN&"CN!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA!!MM!!MM#$HA#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA
!!MM!!MM!!MM!!MM!!MM#$HA4,&&0'.--"53-"54-"52-"42,"42,"66,"64#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!AA!!AA!!CA!"AB!"BB!!AA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!M8!!MM!!MM!!MM!!MM!!MM!!MM!!CA!!AA!"BB!"AB+!CA-!A@-"AB-"AB!"08-"52-!5/>"07!!AL!!MA-!AL!"MB!!7@7!7@-"5/@".8-!5,!".8!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM7!7@!!7@!"(+2!*'E")-3!)'!"M>3!;L!!M;!"<FE")-2!*'3"+'!")+
0">=."@=0!><1!==!">=!"<=!!=;!!==#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!!!!!MM!!MM
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!dd!!dd!!dd!!dd
#$HA#$HA#$HA#$HA!!!!#$HA!!Ma!!!!!!!!!!!!!!!!!!!!-"57#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb
!!bb!!bb!!bb#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA&"GR&"HR&"GQ&"GQ#$HA""GR!"HR""GQ""GQ!!dd!!dd#!Ka"!LZ!!MZ!!MZ"!La!!dd!!dd!!dd!!dd!!dd
!!dd!!dd!!dd!!dd#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM#$HA5+$'1"-*,"51+"84)";2%"C9("<4+":5#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM+"8>*"9>+"8>+"8>+"8>.";C-"=A.";B.":A-"<C!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM,"9>,"9>,"8>,"8>&";C%"=A&";B'":A'":A!!MM!!MM!!MM!!MM!!MM
#$HA!!MM#$HA!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA!!bb!!bb
!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!Mf!!Mf!!Mf!!Mf!!Mf!!Mf!!M~!!M~!!M~!!M~!!M~!!M~2!<f1!=f2!<f
1!=f2!<f2!<f!!MW!!MW!"MV!"MV!"MU!"MU!!MM!!MM!!MM!!MM!!MM!!MM!!Mf!!Mf!!Mf!!Mf!!Mf!!Mf!!M~!!M~!!M~!!M~!!M~!!M~!!<f!!=f!!<f!!=f!!<f!!<f
!!MW!!MW!"MV!"MV!"MU!"MU!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!dd!!dd!!dd!!dd#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!M8!!MM!!MM!!MM!!MM!!MM!!MM!!==!!=;!"<=!">=1!==0!><."@=0">=!"(+1",)3!)'F"(+!"<F!!M;3!;L!"M>7!7@3"+'
E")-2!*'!")+#$HA#$HA#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb#$HA
#$HA#$HA#$HA#$HA!!22""3G""7I""6J""7G""5>""6J!!22""3G""7I""6J!"7G""5>"!6J!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED
!"ED#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!"ML!!MM!!MM!!MM$!MC#!OV!"OD!"MY
$!NC!"MK!"MW!"OD!!QT!"QT%"KA!!PX!"QS#"NK!"QM!"NQ!"QO#"NK#!O^$"MB!"Md!!Md!!Md!!MS!!MS!"MN!"Me!!!!1",<2",O2",}1"=M!";L2"<e!";b!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Lt!"Lu("As("As("As("As("As("As("As!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Mh!"L{
!"M}!"M|!"Ih!"L|$"Jl!"Md!"Mg!!Mg!!MV!!MV!!!!!!!!!!<Q1!<Q!!!!!!!!!"MM!"Md!!!!2",=2",Q2",~!!MM!!MM!!MM!!MM!!MM""MM""MM""MM""MM!"NX"!P^
!!PK$!NI!"MK!"MX!"PE!!QT!"QQ%"KB!!P`!"QT#"NK!"QN!"QO#"NK#!O^$"MB!"NQ2"<M!"<L2"<d!"<d!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!'"@l!!!!&!QU!!!!!!!!!"_|#"Le!"Mf!"_|#"Le!"Mf!!_}!!Ph!!Mh!!Ly&"Gg6"4Y="1j!"1j%"4Y!"UT!"UT!"UT!"UT!"UT!"UT!"UT
!"UT!"UT!"UT!"UT!"UT!"UT!"UT!"UT!"UT!";Q3";P!"MQ3")?!"@Z."@X!"MZ."3L!"L4,"75+!87!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Gg!!Ly!!!!!!!!!!!!/*.1/+02#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!="547">>7"JP5"NZ2"Uc0"Yg0"Yh."Yf-"Ua-"Ua."QX5"FT!!!!>"548Y>>8LLO6"P^4"Vd1"Zh1"^k/"^h/"Tb/"U`0"Q_6"HP
!!!!C7*-="547"><5"FG3"MM0"QV."SW."QQL"#"#"K4#"L4#"K4#"L4#"M4#"I4#"I4#"I4#"I4#"I3#"L4#"L4#"L4#"L4#"M4#"L4#)7%!!!!!!!!!!9,"!8,""7+"!8,
"!8,"!8,"!8,"!8,"!8,"!8,"!8,"!8,"!8,&!N>%!O>%!O?&!N>&!N>%!O?%!O>&!N>%!O>&!N>%!DC%!DC%!DC#!FB%!DC%!DC!!!!!!!!$!EC$!ED#!FD!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-!hq8!ZZs!""!!!!<!Vs6!_x6!_{3!b}
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-!=E0!:E/!;I-!=E/!;Gs!""!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!."YC*"`N)"dN
)"dN)"eN("fN("fN("fN("fN(7fN("fN("fO("fO*"aK-"^Es!""!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$<qz!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!s!"""!sT!!tY!!tZ!!tZ!!tZ%!pZ%!pZ$!qZ$!q^#!r^#!r^"!s_"!s_*!k_+!jPE!MqE!MqB!Pp@!Rq?!Sr=!Ur;!Ws
9!Yu6!_v5!`w3!bx0!ey0!ey-!h|+!j~!!!!!!!!!!!!%!p|(!m|&!o~!!$5!!'=G!oo>!xr!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!D!NoB!Pq@!Rs>!Tu=!UuG!KmC!OnB!Pq@!Rr=!Us!!!!l!rqh!vvc!{|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA4"v`4"v_!!!!!!!!!!!!!!!!!!!!!!!!
8"o`H"L_Q"9XQ"9XQ"9XQ">XQ"HXQ"PXJ"^X?"kg7"sg4"vj4"vf4"vi4"vg4"va4"vZ4"v^4"v^4"v^4"vZ4"v^4"v^4"v^4"v^4"v^4"v^4"v`4"v`#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA"#@(!"A'""@(!"A)!"A&!"A(!"A)""@(!"A)"">&#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HAE+*0-"BK$+K@/A/*!"NN!"NN!-G>0"?H!"NN!"NN!#JH&"IM!"NN!"NN
!"KK""ML!"NN!"NN!"GK#"LH!"NN!"NN!$>G&"I?!"KA!"@L!.)/0"1+."1*$"KB."AKE.*/!"NN!"NN1#>H!"G>!"NN!"NN'"HK!"LH!"NN!"NN$"KK!"KL!"NN!"NN#$LG
!"HL!"NN!"NN'-H>!">G!"AL!+K@1A/*!+*0E+*0-"BK$+K@/A/*!"NN!"NN0"?H!-G>!"NN!"NN&"IM!#JH!"NN!"NN""ML!"KK!"NN!"NN#"LH!"GK!"NN!"NN&"I?!$>G
!"KA!"@L0"1+!.)/."1*$"KB."AKE.*/!"NN!"NN!"G>1#>H!"NN!"NN!"LH'"HK!"NN!"NN!"KL$"KK!"NN!"NN!"HL#$LG!"NN!"NN!">G'-H>!"AL!+K@!+*01A/*D*+2
-"BK$+K@/A.*!"NN!"NN!-F>0"?I!"NN!"NN!$JG'"HL!"NN!"NN!"JK#"LL!"NN!"NN!"GK""MH!"NN!"NN!$=G&"I?!"KC!"@K!/)-0"1*0@2+!*KA!"@L!+)/!"NN!"NN
!"=G',H?!"NN!"NN!"FK#"LI!"NN!"NN!"KK""ML!"NN!"NN!"JH'"HM!"NN!"NN!"G>0#?H,"CK#"L@/".*D,+2#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JF!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JF!!JF!!JF!!JF
!!JF!!JF!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5!Ou!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM/"?j!!!!!!!!!!!!!"M}!!!!!"Ev!!!!!!!!!!!!."Av!!!!!!!!!"=w!!!!!!!!!!!!!"Ky!"M}!!!!!"Ev!!!!!!!!!!!!."Av!!!!!!!!!"=w
!!!!!!!!!!!!!"Ky!!JF!!JF!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!.!@c!!!!!!!!!!!!!!!!
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%"PP%"PQ""UZ""VZ'!Lk'!Lk'!Ml'!Ml""V`""V`'"LV'"LV'!Ml'!Ml#"V`#"V`("LV
("LV-"QX,"RX)"Xk."Xk#"h`#"i_'!Ml""V`'"LV'!Ml""V`'"LV!!Ow!"Th!!JF!!Ow!"Th!!JFC"CR,"rVC"CR,"rV!"Yp!"J_!!JF!"Yp!"J_!!JF!"CR,"rV!"CR,"rV
!!Ow&"Th!!JF!!Ow&"Th!!JF+"Yp&"J_!!JF+"Yp&"J_!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!My
!!MY!!MH)!E4!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!FB!!!!!!!!!!!!!!M?!!M:$!J<!!!!!!!!!!!!!!M|/!?y!!Mt!!M_!"O2!!!!!!!!!!!!!!!!!!MQ
!!M=!!FD-!6<!!!!!!A~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!M|!!M@!!M4$!J5!!!!!!Mq!!Kp!!!!!!!!!!Ms.!@s!!!!!!!!!!Mq!!M5!!M0!!!!!!!!
!!!!!!!!!!!!!!MS!!MH!!PA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM+"RC*"O@,"ZS+"FH#"86!">2#"C7""=.'";4)"E2'"=6#"57#!A?""86$"@3""?0!"C3#"A4
#"=>""J3&"PB$"9D&"Pn$"?>$"E6%"MF%"O:#";0%"ST!!MM!!BC!!BC!"BC!"BC,!BC,!BC,"BC,"BC!"18,"71,!71="18!!CL!!MC+!CL!"MC!!ML!!BC!"AB!"AC!"BC
,!BC-!AC,"BC,"BB""07,"71,!61="18""AK!!LC+!CL!"LC!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!."3T."3S0",2!!!!!!Jv'!A?'!A?'!A?!!MO!%ML#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA/"ju#$HA#$HA#$HA#$HA,!6M/"4I8".+7"/+
(".*?"/*#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA*"dO-"kK&"GD&"^C&"^C,"b;."Z9%"92#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA!!MM#$HA"!Br+!Br#$HA#$HA!!P{$!Mf*"Iz!!!!"!Y}.!Y}!!P{"!Mf""Iz!!!!8"2A8"2A8"2A9"1A%"2A%"2A%"2A%"1A@"<I!!!!!!!!
+"<I!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"Cl!"Cl@"<I+"<I!!!!!!!!!!My!!My-!7L!!Ft1"Ll+"Ai#"Ai!!!!!!!!("<s+"<^("=e-"9s#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA&"CN&"CN#$HA
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!"Ru!!Mh!!Co!!La!"DW!"DC!"F`!"RR!!!!&"Rf6"Fr!"M_!!!!!!!!!!!!!!!!!!!!!!!!!!!!2!<Y("&32!<Y;"=&!"FC3"872!<Y!"FK
!"FK*"DA!"<P!!VN!!SN!!!!!!!!!!!!!!!!!!!!!"7OC"+7!!!!!!!!!"Mi!"-7+"C&!"7W;"37!"7|*"DA!"FC!"<T$"JJ!"Cg!"MJ!!Jd!!MW!!Md#$HA!"MN'"Ga/"?^
'"Ga/"?^!"MU!"HY!"8K!!MM'"GR!!M`.!@Y!"MX!"JZA!;c!"MM!"MZ!!AW("Fm("Fm!"Fm!"MN#$HA!"Fm-!AW'!;c$"JZ!!@Y!!M`!"GR!"MU#$HA!!Md!!MW$!Jd!"MJ
+"Cg!"JJ!"?^("FB!"DA!!MM!"MX!"MZ!"MM!!MM6"8K!"?^7"7G9!SN!"DA2"<T("FK!!<Y("FK6!VN7"7|7"7W!"377"7O!"C&("FC!"=&!!<Y$"87!!<Y!!<YA"&3#$HA
!!!!A"-7!"Mi!!!!!!!!!"+7!!!!!!!!!!!!!!!!!!!!!"Ga!"Ga&"HY#$HA#$HA!"6d!"7e!"7f!"6a!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"85
/"?^!"8K!"?^6"8K!!MM!!MM!!MM#$HA!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!FM!"ML""LL
""LL*!<L%!FM""ML$!HM)!?M!"MK""ML-!5M,!7M-!6M%!FM'!@M!"NL!!MM.!5M-!5M,"3K0"3K-!6M*";L+!;M*!;M-!5M/!2M-!6M/!2M*!;M+!:M/!2M!!MM#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!C`!!C`!!C`!!C`!!C`!"Fi!"Fi!"Fi!"Fi!"Fi!!!!'"ED<"+-
+"D@("GK,"CM,"9=0"<=@,&9@"&;'"ED'"ED!!!!'"H)<"+-<"+-("G@("G@("GK("GK0"?M0"?M!"D=!"D=%!3=!!NN!!8B!!CC#$HA,!C`,!C`,!C`,!C`,!C`)"Fi)"Fi
)"Fi)"Fi)"Fi!!!!$"ED)"+-!"D@!"GK!"CM+"9=$"<=*,&9*"&;$"ED$"ED!!!!!"H))"+-)"+-!"G@!"G@!"GK!"GK!"?M!"?M+"D=+"D=8!3=8!3=!!NN!!NN6!8B6!8B
,!CC#$HA""NO""NO""NO""NO""NO!"NU!"NU!"NU!"NU!"NU!!CC)!EF!"?6"!AF"!AF!!!!("ED9"*+"!AB!!LG("//)!EF)!EF(-?$("?$("GD("GD6#&K6"&L$2#+$"#+
9"/+9"/+!!LG!!LG!!@@!!@@!"??!#??!!NN8"*66"9:#$HA!"NO!"NO!"NO!"NO!"NO!"NU!"NU!"NU!"NU!"NU,!CC"!EF0"?6-!AF-!AF!!!!#"ED-"*+-!AB#!LG8"//
"!EF"!EF)-?$)"?$!"GD!"GD4#&K4"&LI2#+I"#+("/+("/+#!LG#!LG/!@@/!@@0"??0"??!!NN."*6!"9:#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"MC*"fd#$HA!!JK"!LL!!NO!!NO$"JA1"-*&"C1"!8,("fN("<4+"843")2!!La!"LW!!La!"LW+!?I""JW
"!Ii+"BC"#MP""Lc-!@R!#Ma!#L`#!>I"!AC""@R#"JW""MQ""Mb$!Ii!"Lc!"K`0".0!!!!!!!!!!@I,!@I!!Lr!"Jz!!Kr#!Jz2!;j+!=m!!;j%!=m!!JS""K`#!JR!#JX
#!GB!!?O/!?O#"GH!!!!!!!!-&6P!!!!2!4b'!4b6!6U!!6U(!@~!!!!"!IV*!9a*!9a3!4K&!4K!!!!*!97&!<@'!:9+!8:)!:<+!7A(!?<$!<C.!42/!26-!5<*!9>*!:9
#!CB'!;:+!:8,!02$!F@,!77+!78(!;<%!AB,!3;)!8=,!:;+!9=+!44(!9:-!2A*!:B%!85-!2=-!9<+!75-!43+!23-!69-!23!!HA(!98!!CB!!A>+!77+!87!!@>%!??
!!FB,!78/"'3/!///!//+!88*!9J#!H`#!H`!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!LN!!LN!!LN!!LN!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!!!("HQ-!6U-"6T-!6U!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM2H+&!1J=!$MJ!!JM!$=J!2&+%1I=!!MM!!MM!!MM!!MM!!=I!$MJ!!MM!!MM!!MM!!MM!!JM%!IM!!MM!!MM!!MM!!MM!!MI2%<I!!MM!!MM!!MM!!MM!!I<I3%)
2!<I%!IM!!MI%!I<3!)%0".90".90".90".9#!Fe#!Fi#!Gs#!Kz$!Fe$!Fi#!Gs!!Jz.-12.-12!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"!H_#!H^9!1x7!1z%!1|#!0|!!!!!!!!!!!!!!!!!!Le!!Lp!!Lp!!Lp!!Lo!!Lq!!Lq!!L{!!Lo!!Lq!!Lq
!!L{!!Lp!!L{!!L{!!L{,&7=!!Ir!!Ir&!Ir&!Ir!!!!1!9<"!9</!:>$!:=1!;L!!:N0!<;!!892!>m!!>m!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2!>B!!>B!!!!!!Om
!!OQ!!!!2!-Z!!/A!!!!!!!!2!>m!!>m/!:;$!:;2!>Q!!>Q2!>Q!!>Q2!>B!!>B2!:A!!:B!!!!!!!!0!<V!!<V0!=}!!<}0!-}!!!!!!!!!!!!!!!!!!!!!!!!!!!!0!-X
0!<k!!Kj1!;k!!<k!!;k!!<l/!=l!!<k0!<k!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM+)>C!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!;P1!<P!!;P1!<P!!!!0!-W
1!+?0"-8!!!!!!!!&&E?"!>F1!>F!!!!!!LP!!;P1!<P!!!!!!!!!!!!!!!!*!<Y'!<N!!MM!!MM!!MM!!MM'!<Z*#<J!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM3!)+1!-0
/!14!!Lb!"Md!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!Mb!"Ld!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM,'6:+'6:-!@Y+!BU!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM3",;!!@N!!AV!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM/!0D.!0D+!?S(";X-!34
*!9;-!34*!9;)!>>)!>>*!9;-!34%!>>*!9;-!34%!>>,)67+)67#!?S*";X-(98/%0:1.+.2.23J"p}!"p}'!MR!$MV,#LV!!MR2!TY"!Td.!Td!!TY2!8F(!2R"$FV#"Jh
'!8D""Fd20+,.+46#!8F3!2R*!99*!99&!@@3.+-'!@@-!4I-!3L1!+;1!,=/*46!!Mc!!Md!!Md!!Ld!!Lc!!Md!!Md!!Md/-56#!Gu!(K^!!Hq##Ka!#Of!$Ko&!Hp#"Km
#!Gl/!/S1!/S'#8B-'A9(":L/$J;#"J`$!DW""KS""DV""KU""MO""Ja)"EW""Ka$"Dk+!>T1!?V(!>T!!?R)$<()$<()$<()$<()$<()$<()$<()$<()$<()$<()$<(!!Oi
!!Os!!O^!!Ox!!Os!!!!!!Oo!!!!!!O^!!Oo!!On!!Ot!!Nx!!!!!!Os!!!!)$<()$<()$<()$<(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!+!;Z*!<I-!5_.!1h'!AJ,!9I)!<a1!/Q'!@Y.!5M/!4E-!6a-!5^+!7W)!>K1!.I2!,G!!@a&!GH-!;T/!3U+!:F0&,?(!>B0!.E$!Ee2#,F(!@I(&@>'!DA)!?S
!"TQ,!7F)!?E3!*E)$<()$<()$<()$<()$<()$<()$<()$<(.%>H."=G-!-6$!6R3"9_."13*"46"&Jv$&IZ)"EE)"6B9&5W(!B;.!<<#!HG'!BG#"G~%&Gp8$Lt!!!!'#@?
!!Pp!!!!2!<t!!<t2!<t!!<t2!<t!!<t.'YC*"`N)"dN)"dN)"eN("fN("fN("fN("fN("fN("fN("fO("fO*"aK-"^E+'78+'78!!Oe!!Oe!!Oe!!Oe!!Mc!!Ld!!Lc!!Md
!!Oe!!Oe!!Oe!!Oe!!Oe!!Oe!"Of!"Nf!!Oe!!Oe!!Oe!!Oe!!Oe!!Oe!!OT!!OT!!OT!!Oe!!OS!!OT!!OT!!Oe!!OT!!OT!!OT!!OT$%BA.%BA!"O`="O`'(;>1';>!!Ox
!!Ox"!Nx!!Nx!!Ah!!Ah!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Oj!!Oj!!Oj!!Om-!Cv!!!!!!Om!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!Ox!!!!-!7a!!OP!!OP
!!OP!!OO!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!H`!!H`!!!!!!!!!!Nx!!Nx!!BE!!BQ!!BE!!BQ-!Cm!!Cm!!!!
!!!!!!!!!!!!-!Cm!!Cm!!!!!!!!-!Cm!!Cm!!!!!!!!!!!!!!!!!!!!!!!!!!Nd!!NO!!Nd!!MT!!Nd!!NT!!Nd!!NT!!Nd!!NT!!Nd!!NO!!NT!!NT!!Nd!!NT!!NT!!NT
!!Nd!!NT!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lf!!Lf!!Lf
!!Lf!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lv!!Lf!!Lf!!Lf!!Lf!!Lf!!Lf!!Lf!!Lf!!Lf!!Lf!!Lf!!Lf!!Lc!!Lc!!Lc!!Lc!!!!!!!!!!Lt!!Kg!!KY!!Lt!!Lt!!Lg
!!LY!!Lt!!!!!!Lu!!Lc!!!!!!!!!!Lu!!Md!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Om!!Nb"!Nb!!!!!!!!!!!!!!Om!!Cm-!Cm-!7a!!!!!!!!!!Om-!7a!!Om
!!Oo!!Oo!!A`/!A`!!!!!!!!!!!!!!!!!!!!!!!!"!Ky!!Jy!!!!!!!!!!!!!!!!!!!!!!ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON!"ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"NN!#ON!#ON!#ON
!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON52*+0-44!"CG0"CG##CC+"CC*"=Q*"=Q*"=Q*"=Q4"/?5",<4&,62,/0*&=A*&=A-.66/-56-)8;.)8<4"7v4"7v
4"7v4"7v&"7w&"7w&"7w&"7w!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!.!JO!!JO(+KH3*KH!"MS!!!!!!!!!"MS!!!!!!!!2#-:+";D0"1=+";F'"Fd""J`&+>;/!8D""Jh
'$FV!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"!JK%"FQ!!!!!!!!!!!!!!!!#fIM"!HR!!!!!!!!!!!!*!1:-*11-,12!!!!!!!!!!!!!!!!/!Tw#!Tw3"(10",84"'3#!HK
-!:E!!!!!!!!!!!!#"Nl/"Bl#"NT#(NG""Al!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!Eb!!Hh!!!!!!!!&!CS$!?X"!9G$"Kn#"@d""Oq5#(A%!Jh*"@d!!M;#!AY
%!FO*!BN%!>I&!FH&"?F$!MN'!DW!!HX"!DV%!=T'!?C-!:U"!HV"!GK0":E(!FQ&"?S"!DU-">I$!>T&!BK/"@Q"!GO""E_""ER$!Ki""GZ"!G`"#GM"!Gs""@Y""6G""NO
""O`"!Ob""Ov*DIi""Ok#,Ld!"O}#"On""HO0"?L.$AM.+AV0#9W,!CF*"BM*"DT'"HW$.KU.#3?!!!!!!!!'"9H2"7J7!5`9!0F:!(M"!6b$!0E%!(M!!M~%!M~&!Fl$!Fl
!!!!!!!!"!IY*!IY,)79,)79-!@6""GV$!5I&!IG""Ob$"G^#!L_"#Om($?V("GY"!Mw*//?'!HW""Lg#!7G#!L9""K^"!63&!Ii""Of"";L)"FY""Of"(AV'"H^""O`""AL
:"5^&"If&";F/"BT/(BG!!/D>!0E"!IY*!IY1*.:+/:.!"BT!(BG.'5<("AP("Ah-27=.'5H."5`/"Bl/-1.!"Bl1+0.!!!!!!!!1!//.!4;#&;@&!Ew!!!!!!!!"":s""%0
#!FC"!O~!!!!!!!!!!!!!!!!!!!!#";?%!Jv!!!!!!!!!!!!!!!!!!!!!!!!$#>t!!!!!!!!!!!!!!!!!!!!!!!!!!!!"!Kq-"B}!!!!!!!!!!!!!!!!!!!!""O~!!!!.)8C
$!Kz!!!!!!!!!!!!!!!!$8Kg"#CE$!Hc#!Oh"!Or"!Ov#"Ls#"Mo$!KI0"065":u!!!!/!@d,"?Y6"935!0L(!F=+"6:+!5L"!F`"!L}!!!!"!;j%"JJ""Of!!!!!!!!"">}
%"Jd!!!!%"Lu$"O~"#Mx$!KS"!Ld"(OR""Oo""HZ$!KE+%DV$#K`&!IM*&8=!!M|!!!!!!!!!"My!!!!!!!!"#Kd!#Nv!$Ms!!!!!!!!!!!!!!!!!!Mh"!Ms!!!!""Kh!!Mu
!#Mr!!Mh"!Ms!!!!""Kh!!Mu!#Mr120/+!@G#!KC"!KI""E`"!:`#!LR""ON"#Nj#"O`""Fo$"KE%"IT"'OS#"Ow!!!!+!DT""PV"#Oi!!!!!!!!1!>?)!FX%%JU#"Lz(#>r
!!Li!!Li..1,0+01(!Ea"!A~#'A?$!Gq!!!!!!!!#"AL-!,0-!B|"#Iu"!Fp!!!!!!!!!!!!!!!!""06+!DY"!Ox"!Pw!!!!!!!!!!!!!!!!&"9>4/;c""Nd%"Ok!!!!!!!!
!!!!!!!!"$<~4%;F#"Nd"!Oy$"O~!!!!!!!!!!!!!!!!%!I6""Me!"Nt##O~!!!!!!!!!!!!!!!!+!@L,"CM""Oc"!Ox!!!!!!!!$"Ow""Fc2!:;>"192!<K!!!!!!!!%"Jb
7"7E!!!!-!-6!&5W.#4D-#4D-!36+!>C(!4+1!091!091!09,#.,"">@"">@"">@"">@""<?""<?""<?""<?>"Fi""Fi!!!!!!!!+"2.-!/-*"<>""XH""XH+"9D,"6A-"5=
."=C*"=C'!EK/"BE/"Bl%(>9*(;@""Ol!"BE.+56/+46!"Nd""Od/,460+35)*:3*&6<'"@j!"9z'"Af4";f0"9M)"9L4"2W+"2W!!!!,!C|,!CP!!CP!!C|!!!!!!!!!!!!
'!;G+!;H)!:9)!<G)!<D-!7<!!LM!!LL!!LL!!LL!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"Mm!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("Mm#"N4
#"L4#"K4#"N4#"L4#"K4'!/R'!/R'!/R9!0R9!0R9!0R&!;}&!;}&!;}/!:}/!:}/!:}*$@>'$@>2".G1".H."9Z)"9Z8";G#";G#"Ny#"Nd#"NT!"Bl!"Nd#"NT!"F>!"NN
&%IH';<2!"II!"NN!*IC!#DJ!)2?!#JJ!"NN$"KJ)"A4*"EJ;%4?$"KE&"?4'"HH<+3=,!CS,!CM,!CP,"CL!"CL!!CP!!CM!!CS!"JD!"NN+$DJ!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1.-31.-31.-31.-31.-31.-31.-31.-31.-3!!!!!!!!!"JJ!"NN$$KJ!"DJ!"NN$)KE!%3@!%II*;?3!"NN!%II!%3@$)KE!"NN
!"DJ$$KJ'">3!"JJ*#EK!"NN!"JD<+3<'"HH*:@4!"NN!"HI!)2?*"EK!"NN!)ID$"KK)"A4!#IJ$"KE!"NN!#DJ&%IH;$4@&;?2!"NN!"JE!"NN$(KE!"NN!"DJ##LJ*"EK
!"IJ:(5@!%HH!%2>*:?3%"JI&"?3!"NN%$JI*"?4)"FJ!"NN!(JE$"KJ!"GH!#IJ$"KE!"NN!!!!,!Cz!!!!!!!!!!!!!!!!!!!!!!!!,!Bf!!!!!!Cz!!!!!!!!!!!!!!!!
!!!!!!!!!!Bf!!!!!!PP%!QP!!!!!!!!!!!!!!!!!!LL!!LL!!LL!!LL;5+.'$-A@$,8!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0"8|!!!!!!!!!!!!!!!!+"Dh!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!<"->70,5!!!!'6-*$"B--:9,!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"?{!!!!!!!!!!!!$26+!!!!)"?h!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!+6?.!#CJ:$5@%:@3!*2=!!__0!__+,A<-*<>)(BC+(>A,*<>!!!!!!!!!!!!!!!!+(<>/"3A!!!!!!!!!!!!!!ON""ON""ON""ON""ON
""ON""ON""ON""ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON!"NN!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON+"1>+"1>+"1>+#;<+#;<+#;<-$77-$77-$77)#==)#==)#==)-@3)-@3)-@3+#;<+#;<+#;<*#;>*#;>*#;>+$9=+$9=
+$9=-'44-'44-'44-#88-#88-#88+#:=+#:=+#:=+#;>+#;>+#;>)#9;)#9;)#9;+#9<+#9<+#9<)#6=)#6=)#6=))>7))>7))>7+#;<+#;<+#;<)#:=)#:=)#:=-$77-$77
-$77)&=:)&=:)&=:)#==)#==)#==+#9<+#9<+#9<+#;<+#;<+#;<-#88-#88-#88)#==)#==)#==!!!!)"+-;"-@#(,8!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!,",4!!!!!"Cr0"?~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&%-?!!!!!!!!!!!!!!!!'!AN%!AN"!Jk##Ia!!Ik!#Ia+*57.*57+#?=$#>=4!IL(!JG3!JF
'!JF-.32.-23B"OM!"PN,!=C%!=C+"@A"!@A*!BG!!BG/!DS"!DS.!EC"!EC5!RM,!RM$!GF#!GF7!NQ+!NQ:!ST.!RS&$@=($@="$F:%$F:&!CJ'!EK1-14-,443"7m3"7m
3"7m3"7m&"8m&"8m&"8m&"8m(*:8*.8;.+79,,88*"<H*"=G+"@L)"@K!!!!!!!!!!!!!"Gd!!!!!!!!!!!!'"Hd!!!!!!!!!!!!!!!!!!!!!!!!)5B.)"9,!!!!!!!!15)&
!#02!!!!!!!!!!!!;$-*!!!!!!!!!!!!!!!!+-7.!#OB!#GF!!!!!!!!!!!!!!!!&">,!!!!!!!!24*'"#LB!#ON!#G<'"?x5'6+("GP""GO.2+)!#=9!#@<!#J?!#OD&#H;
3#(%/"5_-"5_%"DX!#J9!#OE&#HF(#FC+#C<2#0,4H*%!!!!!!!!!!!!6%66"#NM!#=:!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"DXK$""0#>N!#EN!#GE!#IF!#LH!"LK!"IL
!">I!#)/!!!!!!!!L%""6#8<1#==0#>;3#;94#::4#:?,#BN!#?J04+'!#G;!#KG!#JJ!#DI!#<D!#*-!!!!!!!!'#GA!#JF##K>!#OD+#C<1#=@.#@G&#HN!#IN!#CH!$HB
!#OC##C5'"GJ!#DE2&-:2&-:("@SG(')4#:A,#BC*#DA-#;2)"@S5#9G!#EN!#:E!"99!#<8!">;!"@>!#A@!#=@!#.2!!!!L$""5#9H%#IN!#ON!#OM"#NI$#JG'#GF'#GL
"#EN!%2;!!!!!!!!4,:<!#O86#..""JU!">`-"Ba#"I_+%CK!#BC'$ED!%G6!#OI!#JN!"BJ!";B!#*,%%ED+/3,!#OB##A6.%>6!#OD/#?:4#:>/#?E(#FK##HN!#LJ!#ND
&#F6!!!!3#;?!#FM8!3u8!3u8!3u8!3u$-J?!#HD!8##8!3u8!3uF$()/#=N!#DL!#EE!"ID"#LB%#IE'#DN!#:I8!3u8!3u$!3u$!3u7$7:3#;;3#74$!3u$!3u$!3u%$GJ
))''$!3u$!3u$!3u-!5I-!5I!!!!0#09$#;=#"D8(#B//".:0".:/*/4.)/6-&49-&49,%6:,%7:+&4;+&4;*&6;)%7<!!!!!!!!$"Eq4"3N4",>2"7E$"):&.7<*".l)"=>
!!!!!!!!$"E~4"2E$"+>&"7E6'):2.7<)".n)"<j!!!!!!!!&"Eq8".m&"7E2.7<0")9)"==)"2M@",>!!!!!!!!&"E}("3E/%,>&.7<B")92"7E7".n)"=j!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!"C}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Lx!"M~!"9h!"Lt1"=f!!!!!!!!!!!!!!!!!"Ev
!!!!!!!!!!!!!!!!!!!!!!!!!"Bt!!!!!!!!!!!!!!!!!!!!!!!!!"@s!!!!3"<y!!!!!!!!!!!!!"Ny*"1E!!!!@"/^!!!!!!!!!!!!!"Ks!!!!!!!!!!!!!!!!#"Cj6"9o
!!!!!!!!!"L~K"$&!!!!!"Nn!">T3"<X("Gd+"1HA".I/!;G%!<F/!=J"!;I1!:>$!:>)!>D(!>B(!>C)!>B!!L{"!L{!!L{"!L{(&<:+&<:!!!!!!!!&"Gp""K}""Kt""L}
668?,!FG/!KJ3!MH?!CEW!)-+"5/""<d:"03""6_-!S^A!nR:!ZdF!i_9!I`;!l^%"IH!%II$$JJ!"IH!!!!="'*)"&(#"($,"1.!"4o!!!!!"0A!!!!!"Fq!!!!)";b!"9Q
!!!!!!!!!!!!'"HK)"0N!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0",t!!!!!!!!!!!!!!!!!!!!3"0/!!!!!!!!!!!!!!!!!!!!!!!!+":V!!!!!!!!+":V3")t!!!!!!!!
!!!!!!!!!!!!A"-g!!!!6"#%!!!!!!!!!".D$"Bf!"8N("7B0"5;4"69+">Y!!!!!!!!!!!!!!!!!"Cl!"CS!!!!!!!!!!!!!!!!,"Cm,"CR!"Nd!"NU!"NU!"Nd!"Nd,+8E
!"Ne!"NT!"Nm,"8a!"Nm!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("B`'"Bb/"4G."3H$"3I:"3I""Oc!"Nc""Oc""Ob#"Nc""Ob
""Oc""Ob""Ob!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NU!"NU!"NU%"Jm!"Il)"=j,"CU,"CU,$8J!"BU!"BU!!!!&"IU!"N`!"NP!"IU!!!!!!!!/,23.,1321-./1.-0).7
'!=N)!8Q(!=L4(.8.!=N.!8Q*!=L"#8B5#8B%"2?8"2?$#8:3"8:##<:0#<:'!BP'!BP&!AP&!BP+!SY6!kR<!VdG!da:!H^M!dg5"7|!!!!5!7}!!!!5!7~!!!!!!!!!!!!
!!!!"!8}!!!!#!7}!!!!#!7~!!!!!!!!!!!!!!!!!!!!,"Cj+/DJ5":u)"Dj!"5e."=h!!!!"">W!*By!!!!!"7n1!,B3#+<0&.;+*=42!,F/,3/.,503!/C!!!!!!!!0!0@
-!2T.!5b+#:s*#:s!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(!>Q!!ER!!EL!!EL.%58+%59(!AN/*16.$?J"$@K5!9F!!9F%!CQ%!CQ.#3=
.#3=%!CQ%!CQ%!CQ%!CQ%!CQ%!CQ%!CQ.&3:.&3:.&3:/'18/'18/'18-%5<.%3<-%4;.%3<.&3:-%5<.&3:.&3:.'28-%4</&1:.%3;/.24/+47/(5:/%6=/"6@!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"HD$"HD!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"Ib!!!!!"Mv!!!!!!!!!!!!!!!!!!!!!!!!"jL|
!!!!!"Jg!!!!!!!!!!!!!!!!!!!!!!!!!!M`!"MS!!LX!!MS!!NP"!MU!!NT"!MX!!M`!!MS!!MP!!LU.+4330+,30+,/*25,,9L"(NJ!'NL.!10%!CQ'(AL.+45.+45!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM%!CQ%!CQ$%EN&%EN!!!!!!!!!!!!!!!!!!!!!!!!5"9_!"9_!!!!!!!!*%D{!"D}+,AX",AX)*CZ"*AZ!+OL##JS!*OL#"JY'.@G%/GB
$#JZ")ML!!!!!!!!!!!!!!!!!!!!!!!!)#EH!#EH*#DJ!#DJ,!7V,!7U&!Dc%!Db$!Ip$!Ip"!Iq"!Iq(!Bv(!Bv%!Bu%!Bu'!D^'!D^#!E^#!E^!!Oe!!Oe!!Oe!!Oe'!AP
'!AP%!Et%!Et%!Es%!Es#!Im#!Im#!Il#!Il*%;B*%;B4!4?'!4?)!=`)!=`7!6J"!6J7!6Q!!7Q8!4G#!4G5!9S!!9S!"JV'"D^!"Gf#"En#"Lk'"Hg$"KV'"He#"EZ!"Gf
!"Jk'"Dn!"KV#"JW!"Ji#"Jq#"LQ$"Kd!"LR!"Je""Jq$"Ki#"LV#"IX$!F_%!F_#"Ga$"IX#"IX&"Ga#"C^&"GP#"GP*"C^#"KV)"EZ#"IQ""KV$"IQ""EZ!"IU!"IX%"Jx
&"Ip!"Hp!"Ix%"JY%"IU="2^6"3X!"2^'"3X8"6a5"6W%"6W""6a:"4a6"5_%"5_""4a!!EY!!CO+!DO)!FU!!DO!!FU+!CO*!EY!"DH!"DO*"EM*!DU"!DU+"DO+"DH!"EM
!"EE!!EO)!ET)!FN"!ET*!EO*"EA!!FN!"DL""HI!"IM%"HO%"JL*"EK!"JL#"HO!"EK&"HI+"DL&"IM%"IR!"I^%"I^!"IR!"IH!"DK!"IM%"IT%"JK*"EK!"IL!"DL""HU
*"EK%"HI%"JM//85/!7R0--7,%6C+,8=/004$!Ip$!Ip$!Ip$!Ip"!Iq"!Iq"!Iq"!Iq!!Mt!"Ng!!Ne!!Nm!!MZ#!MU!"Mf!!M{)):M)):M)':O)#>S)!AU)!BU)!BU,):M
,):M,':O(#>S%!AU$!BU$!BU-%5=--5=-"5@+!8E(!>G(!>F*!=H(!>I(!=H+!8E-"5@2.*.(.*.<.*.+-=9-(8A%!HS$!IT!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!LT"!MO"!MN!!NN"!NN!!Li!!M>""MA#"MA!!N?!#MD""MD!%MA"!M}
!"M`!!!!!!!!!!!!!!!!+'/w!!!!!!!!!!!!!!!!!"MD"&MA!!MC#"M}!!!!!!!!!!!!3c'4.".y!!M;!"M`!!!!!!!!!!!!1".y4#'t!!!!!!!!!!!!3!.w!!!!!!!!!!!!
!!!!!!!!!!!!!"Np"#MD"#MA!"NA""NV6#8u!!!!B$+s!!!!!!!!""N|!"MD!"NX!"MnE!(v!!!!!!!!""Mp!"Nq!!M;J_#3!!!!!!!!!#MoE!(x!!!!!!!!I-%h!!!!!!!!
D_):!!!!!!!!!!!!6.7z!!!!5.8f!!!!!!!!!!!!3W,7!!!!!!!!!!!!!!!!!!!!!!!!!!Os"!Nq!!Oq!!Oq!!Or!!Or!!Ol!!M;1!-r6=%0!!!!!!!!!!!!!!!!!!Or"!Nr
!!Oq3/&b/!,q!!!!!!!!!!!!!!!!!18g!!!!.W+7!!!!!!!!!!!!!"MA!!NW!!No!!!!!!!!!!!!"3(e!!!!".7z!"MV!"No!"Nr!"Nq!!!!!!!!!!!!!!!!!!!!!#MB"!M~
!!!!"f#2!!M;!#LA!"MD!!!!!!!!!!(x!!!!!!!!!.%f!"Mp!!!!!#(v!!!!!%8u!!!!!!!!!!!!!$*r!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!LT!!!!!!!!$!HY1"=Y!!Li!!Li!!Li!!Li!!ON"!MO"!MO!!ON"!MN"!NO!!NN!!NO"!NN"!NO!!ON!!NO!!ON6!$%!!M;5!$%!!M;36&$""A9"!GL""LU""MZ4##$!!M;
!!M;)!73"!MO""MW"#MY"#MY"#Nf6!$%!!M;(!=2"!MG""MU"#MW"#MZ""M_"#Nl!!M;-!73"!MG"#MU""M^"#Mf"#Mn"#Mk"#Nt46&$"!MO""MU""M^"#M`"#Mp""Mn""Mz
"#N~,"A9""MW"#MW"#Mg"#Mp"#Mk""Mt!!!!!!!!&!GL"#MY"#MZ"#Mn""Mn""Mt#"M}!!!!!!!!!"LU"#MY""M_"#Mk""Mz!!!!!!!!!!!!!!!!!"LZ!#Mf!#Ml!#Mt!#M~
!!!!!!!!!!!!!!!!!!M^!"Nf!"Nl!"Nt!"N~!!!!!!!!!!!!!!!!!!LO"#HN""AN!"9P"-%%!!M;!!M;!!M;!!M;!"Me"#Md"#Mc"#MU""BU"%/E!!M;!!M;!!M;!"Mh"#Md
""M`""M^"#M^"#Ge!"3J!!M;!!M;!"Mm""Mh"#Mp"#Ml"#Ml!"OY"#GY""/D!!M;!!Mu"#Mw""Mo""Mw!"Of"#M`""Mh""Bd""#&!!!!!!!!!!!!!"O~""Ml""Mh"#M_"#M_
"#8K!!!!!!!!!!!!!!!!"#M~"#Ml"#Mc""Mg"#A^!!!!!!!!!!!!!!!!!!!!""Mo"#Mf""Nj"#Hd!!!!!!!!!!!!!!!!!!!!!!!!!#Mt!#Ml!#Lf!!L^!"Mf!"Ml!"Mt!"M~
!!!!!!!!!!!!!!!!!!LM!!!!!!!!!!!!!!!!!!!!!!!!!!Mu!"Mm!!Mg!!LO""Me""Mh""Mm"!Mu!!!!!!!!!!!!!!!!%#HN"#Md"#Md""Mh"#Mw!!!!!!!!!!!!!!!!,"AN
"#Mc""M`"#Mp""Mo!!!!!!!!!!!!!!!!5"9P!#MU""M^"#Ml""Mw!"O~!!!!!!!!!!!!H-%%+"BU##M^"#Ml!"Of""Ml"#M~!!!!!!!!!!M;>%/E&#Ge!"OY"#M`""Mh"#Ml
""Mo!!!!!!M;!!M;;"3J&#GY""Mh"#M_"#Mc"#Mf"#Nt!!M;!!M;!!M;>"/D+"Bd"#M_""Mg!"Nj"#Nl!!M;!!M;!!M;!!M;J"#&5#8K,#A^%#Hd!#Mf!!!!!!!!!!!!!!!!
!!!!!!!!!!Nu!"Nm!!Mg!!!!!!!!!!!!!!!!!!!!""M{"!Mt""Mh"!Mf!!!!!!!!!!!!!!!!!!!!"#Mv"#Mq"#Ma"#La!!!!!!!!!!!!!!!!!!!!"#Mo"#Mp""N_"#HW!!!!
!!!!!!!!"#M}"#Mt"#Mj"#Mo""Ni"#BL!!!!!!!!!!!!"#Mt"#Ml"#Mg"#M_"#NX3#%%!"M{"#Mv"#Mo"#Mj"#Mg"#M`"#Mb'#;D!!!!!!Mt"#Mq"#Mp"#Mo"#M_"#Mb&#AE
!!!!!!!!!"Mh"#Ma!"N_!"Ni!#NX+#;D!!!!!!!!!!!!!!Lf!#La%#HW+#BL5#%%!!!!!!!!!!!!!!!!,!AL,!5@,!AL!!@L!!@L!!LM!!Lk!!Li!!Li!!Lk!!!!'"Fj!!NO
!!LM!!LM!!LM!!LM!!LN!!LN!!LM!!LN!!LN!!LM!!LN!!LM!!LN!!LM!!LN!!LM!!LM'2?',)78'!Oe!!Oe,)78,*79!(Mn!!Mt!!Mt!!Mt!!Mt!!Mt!!Mt!!Mt!$Mt!$Mx
!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!$Nk!!No!!Np!!Np!!Np!!Np!!Np!!Nn!!Nl!!Nk!%Mx!!M{!!M{!!M{!!M{!!M{!!M{!!M{!!M{!"M~#!MU#!MU#!MU
#!MU#!MU#!MU#!MU#!MU#!MU#!MU!!MZ!!MZ!!MZ!!MZ!!MY!!MW!!MW!!MW!!MX!!MY!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!))=?,)>>-!@j"!@j,!7_"!Kh!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL
!!LL!!LL!!LL0!@N!!@N!!!!/!060!06!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"!AR,!AR!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!=f3!=f"!Bk,!Aj!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2!+{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#/,'#!K=#"OJ#"KN$4&%#"C:"8>7!0B?!-DB!,EC!+DD!+CD!-?B!07>
#"9C######ON##KQ&"JN##ON##ON##ON##ON#(;1&<?3!,NC!!ON!!OP!!OQ!!OQ!!OQ!!OP!!ON!!NN!"DM!+5A#"/9!!!!!!!!!!!!!!!!!!!!"7#""8J7!$OK!!OQ!!ON
!!ON!!OR!!OR!!OU!!OR!!OQ!!OQ!!ON!!LN!#9L!6#$!!!!!!!!!!!!#(;1%8J7!"ON!!OP"!NO!!OR!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OT"!NO!!ON!!9K##/8!!!!
"4&%-<>3!$OK!!OO!!NP!!OL!!ON!!ON!!ON!!OP!!ON!!OP!!ON!!ON!!ON!!OQ!!OP!!LN!%4>#$O8-"C:#-MB!!OQ!!ON!!OQ!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON
!!ON!!ON!!ON!!OS!!ON!!CM##8A2;:4!"OM!!ON!!OR!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OP!!ON!!ON!!OP!!ON!!OR!!MN!%49.2B=!!OP!!OQ!!OP!!OP!!OP
!!OP!!OQ!!OQ!!OP!!OP!!OP!!OQ!!OP!!OP!!OP!!OP!!OR!!ON!!>A-.CA!!OQ!!OR!!ON!!ON!!ON!!OP!!OS!!ON!!OO!!OQ!!ON!!ON!!OS!!OP!!ON!!ON!!OQ!!OL
!!AA--CB!!OQ!!OR!!ON!!ON!!ON!!OP!!OS!!ON!!ON!!OR!!OO!!ON!!OS!!OP!!ON!!ON!!OQ!!OR!!BA.-BB!!OP!!OR!!ON!!ON!!ON!!ON!!OQ!!OS!!OS!!OS!!OS
!!OS!!ON!!ON!!ON!!ON!!OP!!OR!!A>2.>A!!ON!!OR!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OQ!!ON!!ON!!OQ!!ON!!ON!!OL!!>8<14:#!MN!!OT!!ON!!OR
!!ON!!ON!!ON!!ON!!ON!!ON!!OO!!ON!!ON!!ON!!ON!!OQ!!ON!!OG4!&%-"CJ,"DM!!ON!!OT!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OR!!OP!!OR
!!G;##HA7"9C;,5@#!MN!!OO!!OQ!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OP!!OO!!OR!!OA3!)&##@7M###N7""7#9L!!ON!!ON!!OS!!ON!!ON!!ON!!ON!!OP
!!ON!!ON!!OQ!!ON!!OR!!OC-!5,##NA!:O8!!!!A"/9M6##7!9K$!LN!!ON!!OR!!OT!!OQ!!OU!!OQ!!OP!!ON!!OQ!!OR!!O@/!4+1!.(,#6-!!!!!!!!!!!!?#1>G0)/
;$5@,!DM"!NN!!ON!!OP!!OR!!OU!!OR!!OK"!NE+!E96!%#2!.(*#=/!!!!!!!!!!!!!!!!!!!!A#/8.#BO8!8D;$5;2!>B.!BC,!DC,!DC,!D=3!;6#!MD,!C7"#NA/#6-
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$O88#8A/#AH<%493!=@/!AA.!B@/!A<3!83(#HA/#@7!:O8!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MD!!MD!!MM
!!MM!!MD!!MD!!MD&!C2!!MM!!MD!!MM!!MM!!MM!!MD!!MM+"8>*"80+"8>+"8>+"8>.";C-"=A.";B.":A-"<C!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MF!!MF!!MF!!MF!!MF!!MG!!MG!!MG!!MG,"8>,"9>,"8>,"8>&";C%"=A&";B'":A&"<C!!MM!!MM!!MM!!MM!!MM!!MM!!MM
#$HA!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MF!!MF#$HA#$HA#$HA#$HA#$HA#$HA!!MG!!MM!!MM!!MM!!MM!!M7!!MM!!MM!!MM!!MM!!MM!!MM
!!BC!!BC!"BC!"BC,!BC,!BC,"BC,"BC!"18,"71,!71="18!!CL!!MC+!CL!"MC!!7@7!7@,"70>"08,!70!"08!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA"!sT!!tY!!tZ!!tZ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM&!B8&"B86"8B!"8B+"CB
!"CB!!CB+!CB!!MM!!MM!!MM&!B8&"B86"8B!"8B*"DD!"CB!!CB+!CB!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH!!MM
%!ED%"ED*!DE!!DE%!II!!HI!!IH&!HI!!MM!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"$=G"$=G"$=G"$=G@,:2+"53/"'3/"'3/"'3
/"'3"'@;3#IH"QL6"QL6"QL6"QL6-('3()@6()@6()@6()@67';E+#+-+#+-+$+,+$+,*%.-.&96%(D811/.*(3>/*5+2)+-.%731(-.1(-.1(-.1(-.$(I93&12#&2E.)5+
)#972(4..&*15'((!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(';>+.<>*"4.""En!"Mv!"No!"Nr!"Nv!!!!!"N^
!"NJ!"NJ!"NF!"MM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NM!"Mh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!,"Cd!"6M!"8W!"An!"K{!!!!
!!!!!"NJ!"NJ!"NF!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!,"Ca!"3e!!!!!!!!!"MY
!"NL!"NF!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!!!!!!!!!!!!!,"CS!!!!!!!!!!!!!"LX!"N_!"NY
!"Nc!"NY!"NN!"NN!"NN!"NP!"NN!"NN!"NZ!"Nf!"Nc!"N`!"Ni!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"My5"%&!%*L$"8p!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"&;-"BM#"LY!"Nj!!!!!!!!!"NJ!"NJ!"NF!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NM!"Mh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!,"Cd."=Y!"Nu!!!!!"NL!"NM!"NG!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!!!!!!!!!!!!!3"<e!!!!!!!!!!!!!"NW!"NM!"NO!"NQ!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NO!"NO
!"NT!"NT!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!L"#(3".N-"By!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!("5@!!!!!!!!!!!!!!!!!!!!!!!!!"Ng!"NR!"NR!"Nb!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"MG
!"NI!"NI!!!!!!!!!!!!!"Nv,"CM6"8>-"Bj#"L}!!!!!!!!!!!!!"NR!"NR!"Nb!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM
!"MG!"NI!"NI!!!!!!!!!!!!!"Nv,"CK."=o!!!!!!!!!"Nc!"Ne!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NM!"MG!"NI
!!!!!!!!!!!!!!!!!!!!3"<I!!!!!!!!!!!!!"Ni!"Nc!"NY!"Nb!"NY!"NY!"NN!"NN!"NQ!"NN!"NN!"NN!"N^!"Ng!"N`!"Ne!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
,"Bb!!!!3".K-"Bp*"E|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!:"5x!"$<!"8p!"A}!!!!!!!!
!!!!!"NR!"NR!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NM!"MG!"NI!"NI!!!!!!!!!!!!!"No,"CM!"3o!!!!!!!!!"N^
!"NR!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NM!"MG!"NI!!!!!!!!!!!!!!!!!"Nt,"CN!!!!!!!!!!!!!"Nm!"NP!"NQ
!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NP!"NO!"NP!"NN!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mu5"%'!")M!";s!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#":w2"5/*"En""Mv!"Nm!"Np!"Mv!!!!!"N^!"NJ!"NJ!"MF!"NM!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"MM!"Nh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!!"Be!"8L!"AM!"KY!"Nk!!!!!!!!!"NJ!"NJ!"NF!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NM!"Nh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!!"Bd$"=Y!"Mu!!!!!"NL!"NM!"NG!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!!!!!!!!!!!!!!";e!!!!!!!!!!!!!"NW!"NM!"NO!"NQ!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN
!"NM!"NO!"NO!"NT!"NT!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""(.".N!"Ay!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!J"%<6"9W-"Bn#"K{!!!!!!!!!"NJ!"NJ!"MF!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"MN!"Nh
!"Nd!"NS!"NS!!!!!!!!!!!!!!!!!"Ba;"4f!!!!!!!!!"NY!"NL!"NF!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS
!!!!!!!!!!!!!!!!!!!!!"BS!!!!!!!!!!!!""MX!"N_!"NY!"Na!"NY!"NN!"NN!"NN!"NP!"NN!"NN!"NZ!"N^!"Nc!"N`!"Ni!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!"Ny5"%&E"*O3"8p!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"4@!!!!!!!!!!!!!!!!
!!!!!!!!!"Ng!"NR!"NR!"Mb!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"MN!"MM!"NG!"NI!"NI!!!!!!!!!!!!!"Nu!"BL8"7?6"9p
-"B}!!!!!!!!!!!!!"NR!"NR!"Mc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"MN!"MM!"NG!"NI!"NI!!!!!!!!!!!!!"No!"BM;"4p
!!!!!!!!!"N^!"NR!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"NG!"NI!!!!!!!!!!!!!!!!!"Nt!"BN!!!!!!!!!!!!
!"Nm!"NP!"NQ!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NP!"NO!"NP!"NN!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nu5"%'D"+M3"<s!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2":w3"&<!"Aj!"K}!!!!!!!!!!!!!"NR!"NR!"Nb!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"NG!"NI!"NI!!!!!!!!!!!!!"Nt!"BJ$"=o!!!!!!!!!"Nc!"Ne!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"NG!"NI!!!!!!!!!!!!!!!!!!!!!";I!!!!!!!!!!!!!"Ni!"Nc!"NY!"Nb!"NY!"NY!"NN!"NN!"NQ!"NN!"NN!"NN
!"N^!"Nd!"N`!"Ne!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Bb!!!!.".K!"Ap!#D{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!"4w!"LJ+":>3"8>3";F6"8B*":?""KT<"()*"'&>"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"23!"MO!"NO$"KL!":;!"JL3"<<!";=!"IL
3";=$"JL!":<!"JM4":<#"KM1"3=1"<=;"2>,"0D!"=?,"23!"14!"MN,"BB!"BC/"?A<"25/"45+";F."8C+"9?7"5=$"@k7"5>#"Ak""LR!"LQ!"LQ*":J6"8>3";F3"9B
*":J""JT*"((>"&'>"&(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NN!"MN!"JL4";;$"KL!":=3";=$"JJ!":;!"IL4":<#"KM!":<!"JM;"2<1"<=1"3>,"0D!"=?!"13
,"23!"MO!"BC,"BC/"?@/"44;"35+";F+"8C-"9?6"5:#"@M7"5:#"AN""LI!"MI!"MJ+":?!"8B!";F#"9?+":>#"JS="((+"&'+"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!"MO!"NO$"KK!":<!"JL4";<!";=!"JL4";=%"JL!":<!"KM4";<$"KM""2=""<=+"3<3"0D1"=?="141"23!"MM,"BC!"BB!"?A,"44!"35)";F,"8>)"9B$"5?,"@k
#"5>+"Ak!"LQ""KQ""LP*":J$"8B!";F!"8?+":J""KS+"((>"''+"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"MN!"MN!"JK4";<$"KL!";<3"<=%"JL!";;!"JL4";<
$"KM!":<!"KM+"3=""<=""2=3"0D1"=?1"23="13!"MO!"BC,"BC!"?@!"25,"44)";F)"8>+"9B#"5:+"@M#"5:+"AM!"LH""LI>".5!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!1"&,!"NO!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#Nf/"+H!!!!!!!!!!!!!#)G4"94:"5T!!!!!!!!!!!!!!!!!!!!!!!!!!!!0"4W9",<,"3J!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"-Y!!!!!!!!!!!!!!!!!!!!0"&@!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!="03!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!"(F!!!!!!!!!!!!.",J9"+B0"3S!!!!!!!!!!!!!!!!!!!!!!!!!!!!:"5V3":<!"+Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"6e!!!!!!!!!!!!!!!!
!!!!9"&/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""03!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!F")I!!!!!!!!!!!!5",J+"+6,"3V!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!"4Y"":9C"+E!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"6b!!!!!!!!!!!!!!!!!!!!#".6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!8"&@
!!!!/"=z!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"N~5"+H!!!!!!!!!!!!E"*J""96!"4V!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"4Z*",G0"3O!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!A"-o!!!!!!!!!!!!!!!!!!!!*"4.""En!"Mv!"Np!"Nr!"Nw!!!!!"NZ!"NJ!"NJ!"NF!"NM!"MM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NM!"NK!"NU!"NN!"Ni!"Nd!"NS!"NS!!!!!!!!!!!!!!!!,"Cd!"6M!"8W!"Ao!"K{!!!!!!!!!"NJ!"NJ!"NF!"MM!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NM!"NN!"NV!"NN!"Ni!"Nd!"NS!"NS!!!!!!!!!!!!!!!!,"Ca!"3g!!!!!!!!!"MW!"MO!"NF!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM
!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!!!!!!!!!!!!!,"CT!!!!!!!!!!!!!"MY!"N`!"NY!"Ne!"NY!"NN!"NN!"NN!"NP!"NN!"NJ!"NV!"Nd!"Nc!"Na!"Nj!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!"My5"%&!%*L!";x!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!6"&<-"BM#"LY!"Nl!!!!!!!!!"NJ!"NJ!"NF!"NM!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"Ni!"Nd!"NS!"NS!!!!!!!!!!!!
!!!!,"Cd."=Y!"Nv!!!!!"NK!"NL!"NG!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"Ni!"Nd!"NS!!!!!!!!!!!!!!!!!!!!3"<e
!!!!!!!!!!!!!"NX!"NM!"NO!"NZ!"N_!"NQ!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!!!!!"NT!"NU!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!L"#(3"/N-"Bz!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("5?!!!!!!!!!!!!!!!!!!!!!!!!!"Ng!"NR!"NR!"Nc
!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NV!"NM!"NN!"NN!"MF!"NJ!"NI!!!!!!!!!!!!!"Nw,"CM6"8>-"Bj#"L~!!!!!!!!!!!!!"NR!"NR
!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NW!"NO!"NO!"NN!"MF!"NJ!"NI!!!!!!!!!!!!!"Nw,"CJ."=p!!!!!!!!!"Ni!"NE!"Nc!"NN
!"NN!"NM!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NM!"MF!"NJ!!!!!!!!!!!!!!!!!!!!3"<J!!!!!!!!!!!!!"Ni!"Nc!"NY!"Mc!"NZ!"NZ
!"NN!"NN!"NR!"NN!"NN!"NK!"NZ!"Ng!"N`!"Nf!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"CdL"""3".L-"Bq*"E}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!:"5y!"$<!"8p!"A~!!!!!!!!!!!!!"NR!"NR!"Nc!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NM!"NN!"NM!"MF!"NJ!"MI!!!!!!!!!!!!!"Np,"CM!"3p!!!!!!!!!"N^!"NR!"Nc!"NN!"NN!"NO!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NO!"NM!"MF!"MJ!!!!!!!!!!!!!!!!!"Nu,"CN!!!!!!!!!!!!!"Nm!"NP!"NZ!"N_!"MQ!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NO!"Nu!"NO!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!"Mv5"%'!"*N!";t!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
#":x2"5.*"En""Mv!"Nn!"Mp!"Nw!!!!!"N^!"NJ!"NJ!"NF!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NL!"NV!"NN!"Ni!"Ne!"NR!"NS!!!!
!!!!!!!!!!!!!"Be!"8L!"AM!"KZ!"Nk!!!!!!!!!"NJ!"NM!"NG!"NN!"NN!"MN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NK!"NM!"NM!"Ni!"Ne!"NR!"NS
!!!!!!!!!!!!!!!!!"Bd$"=Z!"Mv!!!!!"NT!"Ng!"NG!"NN!"MN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"Ni!"Ne!"NR!!!!!!!!!!!!
!!!!!!!!!";e!!!!!!!!!!!!!"NX!"NN!"NN!"NP!"NP!"NQ!"NN!"NN!"NN!"NN!"NN!"NZ!"NZ!"NO!"NO!"NU!"NU!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""(.".O
!"Az!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!J"%<6"9W-"An#"L|!!!!!!!!!"NJ!"NJ
!"NF!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NQ!"NN!"Ni!"Ne!"NR!"NS!!!!!!!!!!!!!!!!!"Bb;"4g!!!!!!!!!"NY!"NM!"NG!"NN
!"NN!"MM!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"Ni!"Ne!"NR!!!!!!!!!!!!!!!!!!!!!"BS!!!!!!!!!!!!""MX!"N_!"NV!"NK!"N_!"NN
!"NN!"NN!"NQ!"NN!"NN!"N^!"N_!"Nc!"Nz!"Nj!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nz5"%&D"+L3"<y!!!!!!!!!!!!&"I}!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"4@!!!!!!!!!!!!!!!!!!!!!!!!!"Ng!"NR!"NR!"Nc!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NW!"NO!"NN!"MN!"NF!"NJ!"NI!!!!!!!!!!!!!"Nw!"BM8"7?6"9p-"B~!!!!!!!!!!!!!"NU!"NR!"Nc!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NL!"NN!"MM!"NF!"NJ!"NI!!!!!!!!!!!!!"Np!"BM;"4q!!!!!!!!!"Nu!"N_!"Nc!"NN!"NN!"MO!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NN!"NO!"MM!"NF!"MJ!!!!!!!!!!!!!!!!!"Nu!"BN!!!!!!!!!!!!!"Nm!"NP!"MQ!"NP!"NQ!"NN!"NN!"NN!"NN!"NN!"NY!"NZ!"NO!"NO!"NP
!"NO!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nv5"%'D"+N3"<t!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!2":x3"&<!"Aj!"K~!!!!!!!!!!!!!"NR!"NR!"Nc!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NU!"NO!"NO!"MN!"NF!"MJ!"NI
!!!!!!!!!!!!!"Nv!"BJ$"=p!!!!!!!!!"Nc!"Nf!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"MM!"MF!"NJ!!!!!!!!!!!!
!!!!!!!!!";J!!!!!!!!!!!!!"Ni!"Nc!"NY!"MU!"NT!"NZ!"NN!"NN!"NR!"NN!"NN!"NN!"N^!"Nd!"Nm!"Nf!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$Bb!"""-"/L
!"Aq!#D|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"4x!"LJ+":?3"8>3";F6"8B*":?""KU<"()
*"'&>"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"MO!"NO$"KM!":<!"JK3"<<!";=!"IL3";=$"JL!":<!"JM4":<#"KM1"3=1"<=;"2>,"0E!"=?,"23!"14!"NN,"CB
!"BD/"@B<"35/"45+";F."8D+"9?7"5>$"@k7"5>#"Ak!"LR!"MQ!"MQ*":J6"8?3";F3"9B*":K""JT*"((>"&'>"&(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NN!"MN
!"JL4";;$"KL!":=3";=$"JI!"::!"IL4":<#"KM!":<!"JM;"2=1"<=1"3>,"0D!"=?!"13,"23!"NO!"BC,"CD/"@?/"43;"45+";F+"8D-"9?6"5:#"@M7"5:#"AN!"LH
!"MI!"MJ+":?!"8B!";F#"9?+":>#"JS="((+"&'+"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"MO!"NO$"KL!":=!"JL4";<!";=!"JL4";=%"JL!":<!"KM4";<$"KM
""2=""<=+"3<3"0E1">?="241"23!"NN,"CD!"BC!"?B,"45!"36)";G,"8>)"9C$"5?,"@k#"6>+"Ak""KR""LQ""LP*":J$"8B!";F!"8?+":J""KS+"((>"''+"&'!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"MN!"MN!"JK4";<$"KM!";<3"<=%"JK!"::!"JK4";<$"KM!":<!"KL+"3=""<=""2=3"0D1">?1"23="24!"NO!"BD,"CD!"??!"25
,"44)";G)"8>+"9C#"5:+"@M#"5:+"AN""LH!"MI>".5!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"&,!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"+H
!!!!!!!!!!!!!"&04"94:"5U!!!!!!!!!!!!!!!!!!!!!!!!!!!!0"4W9",<,"3J!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"-Y!!!!!!!!!!!!!!!!!!!!0"&@!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!="03!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"(F!!!!!!!!!!!!/"*G9"+B0"3U!!!!!!!!!!!!!!!!!!!!!!!!
!!!!:"5W3":<!"+Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"6e!!!!!!!!!!!!!!!!!!!!9"&/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""03!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!F")F!!!!!!!!!!!!6"*G+"+6,"3V!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"4Z"":9C"+E!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!/"6b!!!!!!!!!!!!!!!!!!!!#".6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!8"&@!!!!/"=z!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5"+H!!!!!!!!!!!!
G"(9""96!"4V!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"4Z*",G0"3O!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!A"-o!!!!!!!!!!!!!!!!!!!!#!Ee"!Ff"!Ff$!Ff$!Ff
"!Ff"!Gg"!Ff"!Fg"!Fg!!Gf"!Ff"!Ff"!Ff!!Gg"!Fe"!Fg"!Ff"!Ff"!Fg#!Ef"!Ff"!Ff$!Ff$!Ff$!Ff#!Hg(!Fe(!Ef(!Ff)!Ff)!Ff(!Ff'!Gg(!Ff'!Gf'!Gf(!Fg
(!Ff(!Ff(!Ff(!Ff(!Fe(!Ff(!Ff(!Ff(!Ff(!Fe(!Ff(!Ff)!Gf)!Ff(!Gf(!Gg!!!!!!!!!!qx'!py!!WX/!WY'"?H)"?>""MU!"Mt!"KT!"6Y!"6K'"?>)"?H!"Mt!"LU
8"7Y#"KT8"6K!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""56:e5#:h'#;>'#;>'#;>-#;>-#;>-#;>'!;@'!;@'!;@-!;@-!;@-!;@'#;>'#;>'#;>-#;>-#;>-#;>
%!?B%!?B%!?B+!?B+!?B+!?B%!?C%!?C%!?C+!?C+!?C+!?C$!@B$!@B$!@B+!@B+!@B+!@B!!!!!!!!!!!!!!!!!!!!!!!!+'75+'75+'750!,33!,33!,36!,3$"Hq"#Zx
!#Zx!!!!!!!!(#>L(">M""KJ/"33-"331!66(!66)!=@)!=@)!=?)!=?-!9;)!9;*!<=)!<=(!>@)!>@)!=?)!=?!!!!!!!!!!!!!!!!!"So)"So!!!!!!Md!!MQ!!Md!!MQ
!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Mc!!MR!!Mc!!MR!!Mc
!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR)"=S)"=S)"=S)"=S)"=S)"=S
)"=S)"=S++98,+4709/F09/F0,/S0#/_0"/`09/F09/F09/F0,/S0#/_0"/`09/F,#<n'#<n*"?j&"?jJ5)+J5)+=36-7)G:6%OB>"HL9#MU2%TS23VB2-VL9.OLG8,-53@5
2%RF>#HN4(QK2%RF>#HN8%KO6)QE3+IF8(IL8)IL8'IO:)GN1&+I1&-I1&+I1&.I1&*I1&*I1&*I2)*F2),F2)*F2)-F2)(F2)(F2)(F57#N5(#15$#,5"##!!!!DK''0AY7
(4kM%,qY%(ub$%xj$"vo$&vl$/vd43fP44fP49BBFC,-71KQ,&dj*%gl)$jn($lr(%lrH>(*7.KK4+PQ1(WW0'YY/&^Z-$bb,#dd2+XWH;*gE*/iD%1WC%3JC$3@C"3@B15%
$$GE$$GE,!Bz!!Bz*!Dz!!Dz*'9?+':>*'9?+':>*'9?+':>*'9?+':>*'9?+':>*'9?+':>*'9?+':>*'9?+':>,!Bz!!Bz*'9?+':>(%FL!%FL!'Si!'Si!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!1"5D)"5D1"5D)"5D!!!!!!!!!+Vb!+Vb!!!!!!!!0"-23"-23",26",2&#BC'#BC""Kl"#Ll!!Pg"!Pg!!Pg"!Pg!!Pg"!Pg"!KI!!JL!$MJ$!JL
!!!!!!!!!!!!!!!!A$-T5"9<7",_!$-T!"9<,",_A$-T5"9<7",_!$-T!"9<,",_A$-T5"9<7",_!$-T!"9<,",_%!EH%!EH+!99+!99)!=<0"01&"Cc+#;R$!Gr$!Gr%1V~
@1V~2$*92$*:1#,<1#+=2"+?2",@2#+@1#,A%#EF%#EF+!99+!99%"EG%"EG+!99+!99)#<>*#<>.%31.%31)#<>*#<>.$32.$32)!<@*!<@."34."34,$750#00,$750#00
2%,+0#0-2%,+0#0-.#34.#34.#34.#34*%<8*%<8*%<8*&<7*!;F*!;F1$->&#C84#'&-"5+'&@6""Je0".90".90".90".9-&4<-&4<-&4<-)49,-48,-48,-48,144-*4<
-*4<-*4<--49-(6@-(6@-(6@-+6=1(-:1(-:1(-:1+-71(-<1(-<1(-<1+-90&/A0&/A0&/A0)/>1)->1)->1)->1,-;6*,46*,46*,46*,4-*,4-*,4-*,4-*,4*'9?*(9>
*'9?*(9>#"KT#"KT#"KT-"5I-"5I+"7I-"7I!!!!!!!!8#3}$#3}!!NO!!NQ!!AK)"EA)!FF3!<F!!NO!!NQ.!AK""EA!!FF!!<F)#OS!#PS0".90".90".90".9/"25,#LR
!#LR0#34,#34$#H=!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!-";l-"6P!!!!B"-X-"1E!"Nn!!!!D"+G!!!!!"Fd!"Nq7"(i!!!!1">y,"B~!!!!!!!!!!!!!"*I!"NN!!!!0&1G!"Nw!"Nv!"NN&"5H!"NN!!!!>"1J!"NN!"N~
!"NN!"=d!"NN!!!!4";f!"NN!!!!!"NN!">{!"NN!!!!!!!!!"NN!"NP!"NN!!!!!"NN!"N^!!!!!"NN!"NN!"NN!!!!!"NN!"NN,"C{!"NN!"NN!"NN!"F{!"NN!"NP)"Fn
!"NN!"NN!"NN!!!!!"NN!"N^("Gv!"NN!"NN!"NN!!!!!"NN!"N^("Gu!"NN!"NP!"NN!!!!!"NN!"N^)"Ft!"NN!"NP!"NN!">}!"NN!"NR+"Dk!"NP!"NS!"NN!"<w!"NN
!"Nh0"?l!"NN!"NZ!"NN!!!!!"NN!"Nq!!!!!"NN!!!!!"NQ!!!!!"NT!"N~!!!!!"NQ!!!!!"Nr#"=S!"Nq!!!!2":G!"No!!!!!!!!%"*,!!!!!!!!."%%!!!!!!!!!"Nz
2"')!"Na!!!!I"##!!!!!!!!!!!!!!!!!!!!!!!!""/K!"Bc7"-I!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"=J/"8I=".9!!!!!!!!!!!!
!!!!!!!!!"F:%"F6/"6.!!!!!!!!!!!!!!!!5"-;!!!!B"-:!!!!!!!!!!!!!!!!!!!!1"37!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2"=v5":vC",=2"=m!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!-":xB"-W!!!!-"6WD"+H!!!!!!!!."0G!!!!!!!!!!!!!!!!!"MW!!!!!!!!!!!!!!!!!!!!0"1I!"NN!!!!!"*O!"Nk!!!!!"NN="2S
!"NN!!!!'"4S!"NN!!!!!"NN!!!!!"NN!!!!!!!!!"NN!"N~!"NN1">v!"NN!"Nm!"=u!"NN!"NN!"NN!!!!!"NN!"N^!"Bz!"NN!"NN!"NN!!!!!"NN!"N^!"Ew!"NN!"NN
!"NN!!!!!"NN!"NN!"Fv!"NN!"NN!"NN("G{!"NN!"NN!"Fm!"NN!"NP!"NN!!!!!"NN!"N^!"Ew!"NN!"NN!"NN!!!!!"NN!"N^!"Cw!"NN!"NM!"NN!!!!!"NN!"N^!">x
!"NN!"NO!"NN0"?v!"NN!"NR!"<p!"NP!"Nh!"NN!!!!!"NN!"Nm!!!!!"NN!!!!!"NW!!!!!"Ng!!!!!!!!!"Ng!!!!!!!!1";C!!!!!!!!#"=4!!!!$"K~!"N|."%1!"Nl
!!!!%"*&!"N|!"Nt!"NyH"$.!"NV!!!!2"((!!!!!!!!!!!!!!!!!!!!!!!!5".I""B`!"-G!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"FH
%"F=/"63!!!!!!!!!!!!!!!!!!!!&"=E/"8F=".5!!!!!!!!!!!!!!!!C",9!!!!1"39!!!!!!!!!!!!!!!!!!!!B"->!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2"=t
2"=r5"->5":n!!!!!"=f!"=N!!!!2"=f2"=N!!!!!"Of!"OO!!!!!!!!!"<v!!!!!!!!!!!!2"<v2"+z2"+Q21+=4"(v4%'I!"Ob!"Nb!"OC!"NC!"Nc!"MN!"MN!"NC!!!!
!!!!2"=f!"=f!"Ne!"Od!"Od!"OT!"OT!"Od!"OT!"OT!"OT2"=N!"=N!"OZ("GT!"GT!"OM#!II(#??(#??-%99.%60)&<;)&<;)&<;'!@@!!!!!!!!&$A>*%<9-%86##E@
2$43*#>;.):4/(054+(,)'>5*&?2+"<C0#250$56!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!'";v,"6X!!!!!",V1"1G!!!!!!!!!"*E!!!!!!!!!!!!!!!!!"Nn!!!!!!!!!!!!!!!!!"NjD"*O!"NN!!!!
."1I!!!!!!!!!"NN4"5T!"NN!!!!!"0P!"NN!!!!!"NN!!!!!"NN!!!!!!!!!"NN!"Nl!"NN0"?t!"NN!!!!!"<v!"NN!"N^!"NN,"Cz!"NN!"NN!!!!!"NN!"N^!"NN)"Fw
!"NN!"NN!!!!!"NN!"NN!"NN("Gv!"NN!"NN!!!!!"NN!"NN!"NN("Gm!"NN!"NN!"F{!"NN!"N^!"NN)"Fv!"NN!"NP!!!!!"NN!"N^!"NN+"Dw!"NN!"NN!!!!!"NN!"N^
!"NN0"?w!"NN!"NM!!!!!"NN!"NR!"NP2"=p!"NN!"NO!">u!"NN!"Nm!"NN!!!!!"NN!"Ni!!!!!"NN!!!!!"Ng!!!!!"Ng!!!!!!!!!"NW!!!!!!!!/"=4!!!!!!!!#";C
!!!!!!!!!"N|@"*&!"Nm!"J~<"%1!"N|#"L{!"N{5"((!"NV!!!!#"$.!"Ny!!!!!!!!!!!!!!!!!!!!>"/J,"B`+"-F!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!,"=E("8F$".5!!!!!!!!!!!!!!!!!!!!("GH$"F=*"63!!!!!!!!!!!!!!!!-"->!!!!!",>!!!!!!!!!!!!!!!!!!!!+"39!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!"<t!"9n!"+9!"<r!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(":l!",V!!!!,"6O!"*F!!!!!!!!1"0E!"Nn!"=y!!!!!"B~!!!!("Gd0"(i!"Nq
!!!!!"Nw.&1G!"NN!!!!D"*I!!!!!!!!!"NN!"1K!"NN!"Nv4"4G!"NN!!!!!"NN!"9f!"NN!"M~2"=d!"NN!!!!!"NN!!!!!"NN!!!!0"?{!"NN!"N^!"NN!!!!!"NN!"NP
!!!!!"NN!"NN!"NN!"Bz!"NN!"NN!!!!!"NN!"NP!"NN!"En!"NN!"NN("G{!"NN!"N^!"NN!"Fv!"NN!"NN!!!!!"NN!"N^!"NN!"Fu!"NN!"NN!!!!!"NN!"N^!"NN!"Es
!"NN!"NP!!!!!"NN!"NR!"NP!"Cl!"NN!"NP0"?}!"NN!"Nh!"NN!#>j!"NN!"NS2"=w!"NN!"Nq!"NN!!!!!"NN!"NZ!!!!!"NN!"N}!"NQ!!!!!"NT!!!!!!!!!"NQ!!!!
!"Mn#":G!"Mp!!!!/"=S!"Nr!!!!!!!!<"%%!!!!!!!!@"*,!!!!!!!!!"N|#"##!"Na!!!!6"')!!!!!!!!!!!!!!!!!!!!!!!!!!!!,".L+"BbA"-I!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("G:$"F6*"6.!!!!!!!!!!!!!!!!!!!!,"=J("8I$".9!!!!!!!!!!!!!!!!!"+=!!!!+"37!!!!!!!!!!!!!!!!!!!!!",:
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"<v!"<m-"-;!"9v!!!!!!!!!!!!!!!!!!!!!!!!-";l-"6O!!!!B"-X-"1E!"Nn!!!!D"+G!!!!!"Fe!"Nq7"(j!!!!1">r
,"C~!!!!!!!!!!!!!"*J!!!!!!!!0&1G!!!!!"Nt!"N{&"4B!"N}!!!!>"1J!!!!!"N~!!!!!"=Y!!!!!!!!4";e!!!!!!!!!!!!!">{!!!!!!!!!!!!!!!!!!!!!!!!!"Bs
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"F{!!!!!!!!)"Fu!!!!!!!!!!!!!!!!!!!!!!!!("Gx!!!!!!!!!!!!!!!!!!!!!!!!("Gt!!!!!!!!
!!!!!!!!!!!!!!!!)"Fy!!!!!!!!!!!!!">}!!!!!!!!+"Dp!!!!!"N~!!!!!"<k!!!!!!!!0"?p!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!4"9{
!!!!!!!!!"Nr#">T!"Nq!!!!2":G!"No!!!!!!!!%"*,!!!!!!!!."&%!!!!!!!!!"Nz2"')!"Na!!!!I"#$!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
#"@I."8K<"0:!!!!!!!!!!!!!!!!!!!!!"E;%"G7."70!!!!!!!!!!!!!!!!!!!!!!!!:"56!!!!!!!!!!!!!!!!!!!!1"37!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/";|
3"<s5":rE"*:2"=g5",7!!!!!!!!!!!!!!!!!!!!!!!!!"Bc""/K7"-I!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-":xB"-W!!!!-"6WD"+H!!!!!!!!."0G!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"2I!!!!!!!!!"*N!!!!!!!!!!!!="2V!!!!!!!!'"4R!!!!!"Nw!"Nr5":n!"Nr!!!!!!!!!!!!!!!!!!!!1">v!!!!!!!!!"=u!!!!
!!!!!!!!!!!!!!!!!!!!!"B~!!!!!!!!!!!!,"Cy!!!!!!!!!"E~!!!!!!!!!!!!!!!!!!!!!!!!!"F~!!!!!!!!!!!!("G{!!!!!!!!!"Fu!!!!!!!!!!!!!!!!!!!!!!!!
!"E|!!!!!!!!!!!!!!!!!!!!!!!!!"Ct!!!!!!!!!!!!!!!!!!!!!!!!!">z!!!!!!!!!!!!0"?v!!!!!!!!!"<r!!!!!"L|!!!!2"={!!!!!!!!!!!!!!!!!!!!!"N~!!!!
!!!!!!!!!!!!!!!!!!!!!!!!1";C!!!!!!!!#"=3!!!!$"K}!"N|."%1!"Nl!!!!%")&!"N|!"Nu!"NyH"$.!"NV!!!!2"'(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!"ED%"G>."74!!!!!!!!!!!!!!!!!!!!%">J."8H<"08!!!!!!!!!!!!!!!!!!!!!!!!1";5!!!!!!!!!!!!!!!!!!!!B"->!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!<"3y3"<p2"=p5",:5":gE"*6!!!!!!!!!!!!!!!!!!!!!!!!""B`5".I!!!!!"-G!!!!!!!!!!!!!!!!!!!!!!!!'";v,"6X!!!!!",V1"1G!!!!!!!!!"*D!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!D"*O!!!!!!!!."1I!!!!!!!!!!!!5"4V!!!!!!!!!"0O!!!!!!!!!"No1">o!"Nr!!!!!!!!!"Nv!!!!!!!!0"?t!!!!!!!!!"<v
!!!!!!!!!!!!,"C~!!!!!!!!!!!!!!!!!!!!!!!!)"Fq!!!!!!!!!!!!!!!!!!!!!!!!("G|!!!!!!!!!!!!!!!!!!!!!!!!("Gu!!!!!!!!!"F{!!!!!!!!!!!!)"F~!!!!
!!!!!!!!!!!!!!!!!!!!+"D}!!!!!!!!!"Ez!!!!!!!!!!!!0"?{!!!!!!!!!!!!!!!!!!!!!!!!2"=s!!!!!!!!!">u!!!!!!!!!"Nw4";z!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!"N~!!!!!!!!.">4!!!!!!!!#":B!!!!!!!!!"N|@"*&!"Nm!"I~;"&2!"N|#"L{!"N{5"((!"NV!!!!#"#-!"Ny!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!,"@E)"8H.",9!!!!!!!!!!!!!!!!!!!!)"FH#"G>*"74!!!!!!!!!!!!!!!!!!!!!!!!!"4K!!!!!!!!!!!!!!!!!!!!+"39!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!%";v!";p!"9g!")6!"<n#"08!!!!!!!!!!!!!!!!!!!!!!!!,"B`>"/J!!!!+"-F!!!!!!!!!!!!!!!!!!!!!!!!(":l!",V!!!!,"6O!"*F!!!!!!!!1"0E
!"Nn!"=y!!!!!"B~!!!!("Ge0"(h!"Nq!!!!!!!!.&2G!!!!!!!!D"*H!!!!!!!!!"N{!"1D!"N{!"Nv4"4G!"N}!!!!!!!!!"8`!!!!!"M~2"=e!!!!!!!!!!!!!!!!!!!!
!!!!0"?{!!!!!!!!!!!!!">u!!!!!!!!!!!!!!!!!!!!!!!!!"B|!!!!!!!!!!!!!!!!!!!!!!!!!"Eu!!!!!!!!("G{!!!!!!!!!!!!!"F~!!!!!!!!("G|!!!!!!!!!!!!
!"F}!!!!!!!!)"F}!!!!!!!!!!!!!"E{!!!!!!!!!!!!!!!!!!!!!!!!!"Cq!!!!!!!!0"?}!!!!!"Ny!"N~!"9d!!!!!!!!2"=w!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mn#";H!"Mp!!!!/"=S!"Nr!!!!!!!!<"%%!!!!!!!!@"*,!!!!!!!!!"N|!!!!!"Na!!!!!!!!!!!!!!!!!!!!!!!!#"$#6"')
!!!!!!!!!!!!!!!!!!!!!!!!)"FE#"H7*"61!!!!!!!!!!!!!!!!!!!!,">I)"8K#"0;!!!!!!!!!!!!!!!!!!!!!!!!#";D!!!!!!!!!!!!!!!!!!!!!",:!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!"2v!";s!"<g.",7!"9q!")7!!!!!!!!!!!!!!!!!!!!!!!!!!!!A"-I,".L+"Bb!!!!!!!!!!!!!!!!!!!!!!!!("Gy-"6N!!!!B"-K."0D!"Nn
!"N~D"+E!!!!!"FP!"Lf:"%<!!!!1">_,"B~!!!!!!!!!!!!#%&9!!!!!!!!0&1G!!!!!"No!"N}&"46!"N}!!!!="2K!!!!!!!!!!!!!"=X!!!!!!!!4";g!!!!!!!!!!!!
!">{!!!!!!!!1">~!!!!!!!!!!!!!"Bs!!!!!!!!0"?w!!!!!!!!!!!!!!!!!!!!!!!!,"C}!!!!!!!!!!!!!"F{!!!!!!!!)"Fu!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!("Gt!!!!!!!!!!!!!!!!!!!!!!!!)"Fy!!!!!!!!!!!!!">}!!!!!!!!+"Dq!!!!!"N~!!!!!"<k!!!!!!!!0"?p!!!!!!!!!!!!!"9h!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nr#"=S!"Nq!!!!2":G!"No!!!!!!!!%"*,!!!!!!!!."%%!!!!!!!!!"Nz2"')!"Na'"H_!!!!!"Nx!!!!!!!!!!!!
)"7G0"5H!!!!!!!!!!!!!!!!!!!!!!!!#"@I/"8I<"/9!!!!!!!!!!!!!!!!!!!!!"F:&"E6/"5.!!!!!!!!!!!!!!!!!!!!!!!!:"56!!!!!!!!!!!!!!!!!!!!7N#&!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"2=2"=v5":vC",?2"=m5"-:!!!!!!!!!!!!!!!!!!!!!!!!!!!!""/K!"Bc7"-I!!!!!!!!!!!!!!!!!!!!!!!!1"4kB"-T!!!!-"6L
D"+C!!!!!!!!-"1G!!!!1";q!!!!4"8C!!!!!!!!!!!!!!!!!!!!!!!!0"/7!!!!!"L}!"*O!!!!!!!!!!!!="2F!!!!!!!!'"4U!!!!!"Nw!"Nr5":o!"Nr!!!!!!!!!!!!
!!!!!!!!1">v!!!!!!!!!"=t!!!!!!!!!!!!!!!!!!!!!!!!!"B}!!!!!!!!!!!!,"Cy!!!!!!!!!"Eu!!!!!!!!!!!!!!!!!!!!!!!!!"F}!!!!!!!!!!!!("G{!!!!!!!!
!"Fu!!!!!!!!!!!!!!!!!!!!!!!!!"E}!!!!!!!!!!!!!!!!!!!!!!!!!"Ct!!!!!!!!!!!!!!!!!!!!!!!!!">y!!!!!!!!!!!!0"?u!!!!!!!!!"<t!!!!!"M|!!!!2"=^
!!!!!!!!!!!!!!!!!!!!!"N~5"8t!!!!!!!!!!!!!!!!!!!!!!!!1";C!!!!!!!!#"=4!!!!$"K~!"N|."%1!"Nl!"Gw%"*&!"N|'"Ht!"NyH"$.!"NV!"EX!!!!!"M{!!!!
!!!!!!!!!"5=!"?~!!!!!!!!!!!!!!!!!!!!!!!!!"FE%"F=/"63!!!!!!!!!!!!!!!!!!!!&"?E/"8E5":m!!!!!!!!!!!!!!!!!!!!!!!!1";5!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!D"+72"=t2"=r5".>D"+:=".5!!!!!!!!!!!!!!!!!!!!!!!!!!!!""B`5".I!"-G!!!!!!!!!!!!!!!!!!!!!!!!*"5j,"6W
!!!!!",I1"1F!!!!!!!!!"*E!!!!("Gh!!!!0"%S!!!!!!!!!!!!!!!!!!!!!"N~F"&;!!!!!"Mx."1I!!!!!!!!!!!!5"3G!!!!!!!!!"1Q!!!!!!!!!"No1">o!"Nr!!!!
!!!!!"Nv!!!!!!!!0"?t!!!!!!!!!"=u!!!!!!!!!!!!,"C~!!!!!!!!!!!!!!!!!!!!!!!!)"Fq!!!!!!!!!"B|!!!!!!!!!!!!("Gy!!!!!!!!!!!!!!!!!!!!!!!!("Gu
!!!!!!!!!"F{!!!!!!!!!!!!)"F|!!!!!!!!!!!!!!!!!!!!!!!!+"Dt!!!!!!!!!"Ez!!!!!!!!!!!!0"?{!!!!!!!!!!!!!!!!!!!!!!!!2"=t!!!!!!!!!">u!!!!!!!!
!"Nw5":_!!!!!!!!!!!!!!!!!!!!!!!!1">u!!!!!!!!!!!!!"N~!!!!!!!!/"=4!!!!!!!!#";C!"Nx!!!!!"N|@"*&!"Nm!"Jo<"%1!"N|#"L{!"N{6"'(!"NV!"GR!!!!
!"Ny!!!!!!!!!!!!/"7;!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"@E("8H-"-=!!!!!!!!!!!!!!!!!!!!("FG$"E=+"53!!!!!!!!!!!!!!!!!!!!!!!!!"4K!!!!!!!!!!!!
!!!!!!!!4q'&!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"11!"<s!"9n!"+;!"<q$"/6!!!!!!!!!!!!!!!!!!!!!!!!,"B`!!!!>"/J+"-F!!!!!!!!!!!!!!!!!!!!!!!!
("G~!",V!!!!,"6D!"*E!!!!!!!!1"0D!"Nn#";i!!!!#"8C!!!!+"DY0"(i!"Nq!!!!!!!!04/9!!!!!!!!D"*I!!!!!!!!!"N{!"16!"N{!"Nv4"5H!"N}!!!!!!!!!"8_
!!!!!"M~1">e!!!!!!!!!!!!!!!!!!!!!!!!0"?z!!!!!!!!!!!!!">v!!!!!!!!,"Cv!!!!!!!!!!!!!"Bz!!!!!!!!!!!!!!!!!!!!!!!!!"Eu!!!!!!!!("G{!!!!!!!!
!!!!!"F|!!!!!!!!!!!!!!!!!!!!!!!!!"Ft!!!!!!!!)"F}!!!!!!!!!!!!!"E{!!!!!!!!!!!!!!!!!!!!!!!!!"Cq!!!!!!!!0"?}!!!!!"Ny!"N~!"8e!!!!!!!!2"=w
!!!!!!!!!!!!!#<c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mn#":G!"Mp!!!!/"=S!"Nr!!!!!!!!<"%%!!!!'"H|@"*,!!!!!!!!!"N|#"##!"Na
)"FT!!!!!"Nz!!!!!!!!!!!!8"7H*"4H!!!!!!!!!!!!!!!!!!!!!!!!("GE$"G6*"6/!!!!!!!!!!!!!!!!!!!!*"?J("8I$".9!!!!!!!!!!!!!!!!!!!!!!!!#";D!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"*:!"<v!"<m,".<!"9u!"*;!!!!!!!!!!!!!!!!!!!!!!!!+"Cb'"3L!!!!A".I!!!!!!!!!!!!!!!!
!!!!!!!!!"MM!"MM!"MM!!!!)">S*"?V'"4<!"MM'"?.*"=+!!!!!"MM554/!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MM!"D}*"=S*"?V'"4<!"MM'"?.*"=+!!!!
!"MM554/!"MM!"MM!"MM!!!!!"MO!!!!!"MM!"MV!"MM!"MM!!!!)"=R)"@V'"4<!"MM'"A/)"=,!!!!!"MM554/!"MM!"MM!"MM!"C}!"MM!!!!!"MN!"MM!"MM!"NM!!!!
*"=S*"?V("2:!"MP("?.*"=,!!!!!"MM762/!"MM!"MM!"NN!!!!!"MP!!!!!"MM!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"Ns!"Ns!"Nt!!!!!"Nq!!!!!"Ns!"Np!"Nn!"Ns
!!!!!!!!!!!!!"No!"Nq!"No!"Nr!!!!!!!!!!!!!"Nn!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"L|!"8f!"Kq1"<d!!!!!!!!!!!!!!!!!);s!!!!0"?p!!!!!"Fe
!%>_!"@N!"+6!"?Y."36!&?f!"MM!"MM!"MM!"Ev!"MM!!!!!"MM!"MM!"MM!!!!!"Bu)"=S)"@V'"3:!"M{'"?.)"=+!!!!!"MM663/!"MM!"MM!!!!!"?s!!!!4";x!"MM
!"MM!"MM!"Ny*"1Y)"=S)"?V'"18!!!!'"?0)"=,A".^!"MM771/!"MM!!!!!"Kr!"A|!!!!!!!!!!!!!!!!!!!!!"Dj!"=l6"9n6"9k!!!!!!!!!"N|6"#$1"(6M"""I"&7
!!!!!"Nm!">T!"Is!!!!4";W""Mg-".F!"Do!!!!B"-G)"DK!!!!2p+,I?&.!!!!!"Nt!"BZ1">a!"Nq!!=W4";Z!"Nh3"(A;)4G)"DM!!!!!!!!!!!!<"(*"",%)"%'#"&#
-"/&"";?/":D!%;z,"-G*"(*!!!!!!!!!!!!!!!!)":d!!!!!!!!!!!!!!!!'"HJ!!!!!!!!!!!!,"Cu&";L!!!!!!!!!!!!!!!!&";N6"#7!!!!!!!!!!!!!"(E!!!!!!!!
5".*!!!!!!!!!!!!!!!!+"@z!!!!!!!!!!!!+":W5"$D!!!!!!!!+":V!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!B"-Y!!!!!!!!$"<~!!!!!!!!!!!!!!!!!!!!$"Bd!!!!
)"5@!!!!%"Ch0"6=5")/6"46+"DL<"+)!!!!-"?N!"MM!"MM!"MM!!!!)">i'"?V5"4<!"MM*"?.)"=?!!!!!"MM'64/!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MM
("F~)">S'"@V5"4<!"MM*"?.*"<+!!!!!"MM'64/!"MM!"MM!"MM*"D}!"MM!!!!!"MM!"MM!"MM!"MM!!!!)"=S'"?V5"4<!"MM)"@.)"=,!!!!!"MM'64/!"MV!"MM!"MM
!!!!!"MN!!!!!"MM!"MM!"MM!"MN+"D{*"=S("?U6"3:!"NN)"@/)">,!!!!!"MM(82.!"MM!"MM!"MM!!!!!"NP!!!!!"MM!"MM!"MM!"MM!!!!!"MP!!!!!"MM!"Nj!"Nj
!"Nj!!!!!"Nj!!!!!"Nj!"No!"Nm!"Nt!!!!!"N{!!!!!"No!"Np!"Nn!"Ns!!!!!!!!!!!!!"Np!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Kr!"Kf1"<W!"Li!"8U!!!!
!!!!!"Ns!"Ni0"?a!!!!!";^!!!!!"?c!">_!A>N38.6!"@W!"+6!"?_!"MN!"MM!"MM-"A{!"MN!!!!!"MM!"MM!"MM!!!!!!!!)"=S'"?V6"3:!!!!)"A.)"=+!!!!!"MM
'73/!"MM!"MM!!!!!!!!!!!!!!!!!"MM!"MM!"MM!!!!A".Y)"=T'"?V7"18!!!!("A/(">,*"1^!"MM'82.!"MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5":p!!!!
!"=s!!!!!!!!!!!!M""%J"%B6"#$0"+<!!!!!"Nv4";`!!!!!!!!!">`""M_B"-F!!!!!!!!,"/E)"DN!!!!I&&;2")*!!!!!!!!2!=j!"Ak!"Nr3"<Y!"=Y""MeJ"%A#,9A
)"FN%"AK!"EK+"&&2".3'"ES0"-J!#AG!!!!!"+H*"(&!!!!!!!!!!!!!!!!!"<O!!!!!!!!!!!!!"Nu."8O!!!!!!!!!!!!!"CS.":,!!!!!!!!!!!!!!!!.";+M""#!!!!
!!!!!!!!!!!!!!!!!!!!!#HH!!!!!!!!!!!!!!!!""BO!!!!!!!!!!!!*":)L"#D!!!!!!!!)";)!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"5C!!!!!!!!;"4t!!!!!!!!
!!!!)"6g!!!!1"6G>#1k@"+,("=k."9J5"55&")&H!'&3",*:"*+!!!!."?P!"MM!"MM!"MM!!!!)"=+&"?.464/!"MM)"?V(">S!!!!!"MM&"4<!"MM!"MM!"MM!!!!!"MM
!!!!!"MM!"MM!"MM!"MM!!!!)"<+&"?.464/!"MM("@V(">S!"F~!"MM&"4<!"MM!"MM!"MM!!!!!"MM!"D}!"MM!"MM!"MM!"MM!!!!)">,&"@/464/!"MM)"?V)"=S!!!!
!"MM&"4<!"MV!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MN!!!!(">,&"@/582/!"MN(#?U&"Fj!"C|!"MM&A3:!"MM!"MM!"MP!!!!!"NM!!!!!"MM!"MM!"MM!"MP!!!!
!"NM!!!!!"MM!"Mj!"Mj!"Mj!!!!!"Mj!!!!!"Mj!"Nr!"Nt!"N}!!!!!"Nr!!!!!"Np!"Nr!"Ns!!!!!!!!!"Nr!!!!!"Np!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
""Mi6"9U#"Lf""<W#"Lr!!!!!!!!!!!!3"<^!"Nk!">a!"Ns+"Db0"?^."AWC",6/"@N.".6/"@a!"MN!"MM!"MN!!!!!"Nx!"B{!"MM!"MM!"MM!!!!!!!!'"?+&"@.573/
!!!!)"?V)"<S!!!!!"MM&"3:!"MM!"MM!!!!!!!!!!!!!!!!!"MM!"MM!"MM!!!!4"1^)!>-&"A0682.!!!!)"?V)"=T!"-Y!"MM'"18!"MM!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!1">q!!!!!!9m!!!!!!!!!!!!6"#$6"2P!!!!!"$=!!!!!"Nv0"?`!!!!!!!!!":`!"L_4".E!!!!!!!!!",F""DN!!!!4"**!5&;!!!!!!!!-!Bl!!@j!!Ns
1">Y!";Y!"La3+9B!"$A!"EN!!!!D")>A"%%E"'<3"2pC",`&"<g,(Cb4"8F<")&!!!!!!!!*"DW+"BN,":6!!!!!!!!!"MX""BE,"<(!!!!!!!!!!!!!"B<.";*!!!!!!!!
!!!!!!!!.";,6"#7!!!!!!!!!!!!!!!!!!!!!!!!*"1n!!!!)"*,!!!!!!!!$"@9!!!!!!!!!!!!*":(6"$D!!!!!!!!*":(2"={!!!!!!!!!!!!F")V!!!!!!!!!!!!!",5
!!!!!!!!/"<z!!!!)"60!!!!""Ev!!!!)"BP1"7m1"51#"Du%"4,."A:-"4&6"%&!"C2+"(f!!!!#"?P!!!!!"MM!"MM!"MM!!!!("=+)"?.&54/!"MM&"?V("=S!!!!!"MM
4"4<!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MM!!!!("=+)"?.&54/!"MM&"?V("=S*"D}!"MM4"4<!"MM!"MM!"MO!!!!!"MM!!!!!"MM!"MV!"MM!"MM!!!!(!>-
)"?/&54/!"MM&"@V)"=R!!!!!"MM4"4<!"MM!"MM!"MM!"F~!"MN+"C}!"MM!"MM!"MM!"MP!!!!("=,("?.&62/!"MM&"?V("=T!!!!!"MM5"2:!"MM!"MM!"NP!!!!!"MN
!!!!!"MM!"MM!"MM!"NM!!!!!"MM!!!!!"MM!"Ms!"Mt!"Mq!!!!!"Ms!!!!!"Ms!"Nr!"Ns!!!!!!!!!"Nr!!!!!"Np!"Nq!"Nr!!!!!!!!!"Nr!!!!!"Np!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!#"Lp""<d""M|6"9f!!!!!!!!!!!!!!!!!">p!!!!3"<s!!!!/$@m/"@h0"?Y.".6."ANC!,7'"H_!"MM!"MM!"MM!!!!!"MM)"Ev!"MM!"MM
!"MM!"N{!!!!)"=+)"?.&63/!!!!&"@V)"=S,"Bu!"MM5-3:!"MM!"MM!!!!!":x!!!!/"@s!"MM!"MM!"MM!!!!!#-Y)"=,)"?/'71/!"My'"?V)"=S4"1Z!"MM7"18!"MM
!!!!!!!!!!!!#"Lr-"B{!!!!!!!!!!!!!"8n!"8m*"Ej1">k!!!!!!!!!!!!!!!!!#%36"#$6"(7!"N|!"Nm!":W!!!!%"Jt0"?T!"Lg!",G!":m)"Fo4"/F""DK!!!!!K%,
#";?!"N~!"Nt!"=a&"I^!"Ns!";Z/!@X!"Mh!"3G3"+A""DM)"AB,"1,>"&%/".+#"FB,"2Y*"EZ6"9L4";M>"0:!!!!!!!!*"ER."@M1"<I!!!!!!!!!#L`""IV)"8O!!!!
!!!!!!!!.">N'":O!!!!!!!!!!!!!!!!&";M!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"JG!!!!!!!!!!!!!!!!+"@a!!!!!!!!!!!!+":V!*"6!!!!!!!!+";V*"Ep!!!!!!!!
!!!!2"-U!!!!!!!!!!!!/"5L!!!!!!!!!"3s!!!!!!!!!!!!!!!!!!!!("6x@")K$"+K!!!!0",@%"5hJ,%5!%(=5"4g+"*+#">Z!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*(""!!!!!!!!!!!!!!!!)"F}!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"E~!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"@U9"4H!!!!!!!!4"4<!!!!!!!!!!!!!!!!!!!!+"D}!!!!!!!!!!!!!!!!!!!!(">,("@/&72/!!!!&"?V("=T!!!!!!!!5"2:!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""Ms!"<e!"N~4";i!!!!!!!!!!!!!!!!!">o!!!!!!!!!!!!/"@M1">z0"?Z."-5."ANB0-7&"I_!!!!!!!!!!!!!!!!
!!!!)"Fw!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""J~!!!!,"Cv!!!!!"Gz!!!!!!!!!!!!!"9x!!!!."At!!!!!!!!!!!!!!!!!",E&"CH("@/'81/!"Ny'"?V""D~
3"4_!!!!6"29!!!!!!!!!!!!!"<~#"Ls-"Bz!!!!!!!!!!!!!"6m!"8j)"Fk1">m!!!!!!!!!!!!!!!!!$""5"&(5")<!"N~!"Nn!":W!!!!%"Jt/"@U!"Ie!"-H!!!!)"Fm
3"3H!!!!!!!!'b""!"=@!!!!!"Nt!"=a("G^!SNq!":X1">W!"Ce!%)B2"5A!!!!!!!!)"@A="'&-"0+#"GD!!!!'"3B!!!!("GA+"Dq1"<H!"8Q!!!!!#MR!"Hv)"8N!#.L
!!!!!!!!""Ku'"Hm!!!!!!!!!!!!&"Ij!)'l!!!!!!!!!!!!!!!!1",D&"IL!!!!!!!!!!!!!!!!!!!!!!!!+":W!!!!!!!!+";V!!!!!"$l!!!!!!!!-"0&!!!!!!!!/"6N
!!!!!!!!!!!!)"0E!!!!!#7M'"8zA")G$",N!!!!!!!!!!!!-",:!!!!!!!!!#?V!!!!!$0D!!!!!!!!!!!!!!!!&";}!!!!F")?!'%.5"1d+"*+!!!!%">X!!!!!!!!!!!!
!!!!!!!!!!!!6"9p&"?.464/!!!!)"?V(">S!!!!!!!!&"4<!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!7"8VF%""!!!!!!!!)"?V(">S!"F~!!!!&"4<!!!!
!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)4?V)"Bg!"Dt!!!!&^4<!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(">,&"?/682.
!!!!("?V&"Fj!"C|!!!!&A3:!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nk5":V""Mg!"=X""Mm&"077"18!!!!3"<_!"Nh!n>`!MNn("Gt0"?g-"BVC",8
/"@P!!!!/Y@_!!!!!!!!!!!!!!!!!!!!!"B{!!!!!!!!!!!!!!!!!!!!5":t&"@.573/!!!!%"CH7"17!!!!!!!!%"05!!!!!!!!!!!!."A|!!!!!!!!!!!!!!!!!!!!!!!!
4"1Q5":r&"A/682.!!!!&"CH&"CH!".^!!!!&"05!!!!!!!!!!!!!!!!!!!!!"7F!!!!!!!!!!!!!!!!!!!!!!!!!"8^!!!!!!!!!!!!!!!!!!!!!##'!"$@!!!!!"Nx0"?`
!!!!!!!!!";a!"Fa3"1H!!!!!!!!!"-H!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nt
!!!!!!!!'"H}!!!!!!!!!!!!!!!!!!!!!!!!*"E~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"D}!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-"B|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"Ik5":A0".9""M|6"9f!!!!!!!!!!!!!!!!!!!!!!!!)"Fw!!!!!!!!!!!!!!!!!!!!
!!!!+"Dv!!!!!!!!!!!!!!!!!":w!!!!/"@s!!!!!!!!!!!!!!!!!",F!"Nz4"0Y!!!!!!!!!!!!!!!!$"Ks!!!!!!!!!!!!!"5m*"Ej!!!!!!!!!!!!!!!!!!!!!"Ny!"Ii
!"4S2"8C*"<S*"?V'.28!!!!(!?/6"7c!!!!!!!!762/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Lx!"M~!"9h!"Lt1"=f!!!!!!!!!!!!!!!!!!;t!!!!%"Jz
!!!!!":E!">P!"7D!#+6!">Y)"6:!">i!!!!!!!!!!!!!"Ev!!!!!!!!!!!!!!!!!!!!!!!!!"Bt)"Dj)"@V'"3:!!!!'"?.7"8V!!!!!!!!663/!!!!!!!!!!!!!"@s!!!!
3"<y!!!!!!!!!!!!!"Ny*"1E)"=S)"?V'"18!!!!'"?.9"4H@"/^!!!!771/!!!!!!!!!"Ks!"A{!!!!!!!!!!!!!!!!!!!!#"Cj!"=n6"9o!!!!!!!!!!!!!"L~!"Cs3"&6
K"$&!!!!!!!!!"Nn!">T!"=b!!!!3"<X("Gd+"1H4"%,!!!!A".I!!!!!!!!"&""9"6y!!!!!"Lg!"BZ'"Hp!"Gd!"=V)"Fi)"=U""=D:"5V!!!!!!!!="'*)"&(#"($,"1.
!"4o!!!!!"0A!!!!!"Fq!!!!)";b!"9Q!!!!!!!!!!!!'"HK)"0N!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0",t!!!!!!!!!!!!4"69!!!!3"0/!!!!!!!!!!!!!!!!!!!!
!!!!+":V!!!!!!!!+":V3")t!!!!!!!!!!!!!!!!!!!!A"-g!!!!6"#%!!!!!!!!!".D$"Bf!"8N("7B0"5;!!!!!!!!!!!!!"(8!!!!!!!!!"8V!!!!'"4D!!!!!!!!!!!!
!!!!$$Cl!"AS5"*/2#'+*"EL<"**!!!!+">Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("G~
!!!!C"#"!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"E}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"@.&"CH!!!!!!!!'64/!!!!!!!!!!!!("G{
!!!!!!!!!!!!!!!!!!!!!!!!+"D{*"=R'"?U7"29!!!!)"@/&"05!!!!!!!!(82.!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Jf!"Lg1"=X!"Mk!"9V!!!!!!!!
!"Nm!"Nh0"?`!!!!!";_!!!!!"?h!"?K!">N3".5!"AV!"+8!"?a!!!!!!!!!!!!-"B{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!4";y!!!!!!!!!!!!!!!!!!!!!!!!A".P9"4H'"?V7"18!!!!6"9R5":r*"2_!!!!6"7c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5":e!!!!!*=u
!!!!!!!!!!!!!!!!J"%@5"%&$"5S!!!!!"Nx4";a!!!!!!!!!">`$"KaA".H!!!!!!!!+"1H!!!!!!!!-3Ag2!),!!!!!!!!!!!!!"Ak!#Nr3"<Y!#=Y+"DXJ"%B0"+A&"@I
("<u+"'&2"06%"GT!!!!%")%!!!!!!!!!!!!!"=P?",.!!!!!"Nw!!!!."8L0"8I!!!!!!!!!"Lr!"Gc!!!!!!!!!!!!!"HiG"(p!!!!!!!!!!!!!!!!!!!!!"HJ!!!!!!!!
!!!!!!!!!!!!!!!!*":(!!!!!!!!)";)7"8SI"&u!!!!!!!!!!!!!!!!!!!!*"6L!!!!M""#!!!!6"0A)"?l2",+5"3L6"9m@"/T!!!!!!!!!!!!6"+u!!!!!!!!4";O!!!!
1">c!!!!@"""!!!!("@j.";M6"57!%$&D"+*)"2,:"*+,">P!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!:04_!04_)"F|!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"E~!!!!!!!!
!!!!!!!!!!!!%">/!!!!!!!!!!!!&"?V("=S!!!!!!!!4"4<!!!!!!!!!!!!!!!!!!!!*"E}!!!!!!!!!!!!!"Nz!"D{!!!!!!!!!!!!!!!!&"@V)"=R!!!!!!!!4"4<!!!!
!!!!!!!!!!!!!!!!,"C|!!!!!!!!!!!!!!!!!!!!(">,'"A/&72.!!!!&"?V("=T!!!!!!!!5"2:!!!!!!!!!!!!!!!!!!!!,"C{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"Np/"@M*"4B!!!!4";r!!!!0"?L3"-3!!!!!!!!/"@MC",50"?^!!!!!!!!!!!!!"Cy!!!!*"Ex!!!!!!!!!!!!!!!!!!!!)"=+)"?.&63/!!!!&"@V)"=S
!!!!!!!!5-3:!!!!!!!!!!!!!!!!!!!!,"Cw!!!!!!!!!!!!!!!!!!!!)"=,)"?/'71/!!!!'"?V)"=S,"Cu!!!!7"18!!!!!!!!!!!!!!!!!!!!."Ax!!!!!!!!!!!!!!!!
!"8j!"N~2"=g!!!!!!!!!!!!!!!!!##.!"Nx6"%4!!!!!!!!!!!!!!!!&"It!!!!!!!!!!!!!"7l*"Ei!"N~!!!!!!!!!!!!5"'+!"N~!"Nr!":`-"BY!"@I!"+64"--!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2"..!!!!!!!!&"22!!!!A"->!!!!!!!!!!!!!!!!D"%,,"3JD"+-
!!!!!!!!!!!!!!!!!!!!0"/@6"76!!!!!!!!!!!!E"%-)"-,!!!!!!!!."4HE"*/!!!!!!!!!!!!!!!!>"14!!!!!!!!!!!!1"23!!!!!!!!;"45!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"">X!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"G~!!!!!!!!!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!"Dv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"C}!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"Ca0"?:D"+5#"Lg""<W#"Lm!!!!!!!!!!!!!!!!!!!!!"A{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
/"@z!!!!!":~!!!!!!!!!!!!!!!!4"0O!!!!!",X!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ie0":N!"4=!!!!!!!!!!!!!!!!!!!!'"?+
&"@.573/!!!!)"?V)"<S!"B{!!!!&"3:!!!!!!!!!!!!!!!!!!!!!"Az!!!!!!!!!!!!!!!!!!!!)">,&"A0682.!!!!)"?V)"=T!!!!!!!!'"18!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!2"=d!!!!!"8j!!!!!!!!!!!!!!!!6"%6!!!!!"#0!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#%)!!!!!"N|-"Bc
!":Q!"@G4"-2!"+/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"+A!!!!!!!!."/5!!!!!!!!!!!!!!!!(".M!!!!
!!!!+"4E&"HP2"-3/"%D!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!G"%3!!!!!!!!%%JV)"4<!!!!!!!!-"BS!!!!0"0G!!!!!!!!!!!!!"0M!!!!!!!!%"?R
!!!!!!!!!!!!!!!!D"+x!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"">P!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ny!"F|
!!!!!!!!!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"C}!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ai!"=H!"*8!"Ko1"<c!!!!!!!!!!!!!!!!!"Ew!!!!!!!!!!!!!!!!!!!!!!!!!"Cv!!!!
!!!!!!!!!!!!!!!!!!!!!"?r!!!!4";x!!!!!!!!!!!!!"Ny+"0F!!!!B"-X!!!!!!!!!!!!!"Jp!!!!!!!!!!!!!!!!%"@j7"8m!!!!!!!!!"Kz!!!!%"J^%":P:"5H!!!!
!!!!!!!!!!!!!!!!)"=S)"@V'"3:!!!!'"?.)"=+!!!!!!!!663/!!!!!!!!!!!!!"Bw!!!!!!!!!!!!!!!!!!!!!!!!!"Bu)"=S)"?V'"18!!!!'"?0)"=,!!!!!!!!771/
!!!!!!!!!!!!!"@w!!!!!!!!!!!!!!!!!!!!!"N{!"<g!!!!6"9j!!!!!!!!!!!!!"Nx4"%4!!!!K"$5!!!!!!!!!!!!!"Hp!!!!!!!!!!!!!"N~""Ci5":l!!!!!!!!!"L~
!!!!I"&*!!!!!"Nr!"AX4";_."AC."-3C",/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$"&&!!!!
!!!!<"%$!!!!!"HY/"6P!!!!!!!!!!!!!!!!/".31"16!!!!!!!!!!!!!!!!!!!!D")69"/:!!!!!!!!0"-.!!!!!!!!!!!!!"IY2"/8!!!!!!!!!!!!!!!!1".<!!!!!!!!
!!!!B"-7!!!!!!!!0"::!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/">Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!+"D~!!!!!!!!!!!!!!!!!!!!!!!!("G~!!!!!!!!!!!!!!!!!!!!!!!!*"E}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("G~
!!!!!!!!!!!!!!!!!!!!!!!!+"D|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Hf!"9C1"-4!"Li!"8U!!!!!!!!!!!!!!!!-"B{!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!4";y!!!!!!!!!!!!!!!!!!!!!!!!B"-N!!!!+"0Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!%"JT:"5L%"8B!!!!!!!!!!!!!!!!,"C{)"=S'"?V6"3:!!!!)"A.)"=+!!!!!!!!'73/!!!!!!!!!!!!-"Bz!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"=T'"?V7"18!!!!
("A/(">,!!!!!!!!'82.!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"9_!!!!!"<o!!!!!!!!!!!!!!!!K"$6!!!!4"%6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!3"((!!!!!"Nq4";_!"AT."AEC",1."-/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!")A!!!!!!!!!!!!!!!!!!!!""8J
!!!!0"./!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"+&!!!!!!!!7"23!!!!/"5v!!!!!!!!&"$<!",Q!!!!!!!!%"%;9>-1!!!!!!!!-"3{!")=!!!!!!!!1">i!!!!
!"1E!!!!!!!!!!!!("6H!!!!!!!!!"2Q!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0"4|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"?P!!!!+"Bg.",AH"$3
)".z%"F~!"Jv!"Jw!"Jw!!!!!!!!!"Np!"Np!"Np!"Jw!!!!!!!!!!!!!!!!!!!!!"3{4"3j!!!!!"N}!"N~!"N|!!!!!";w1">e!!!!!"Nw!"Nz!"Nz!"N{!!!!0"?}!"Ns
!"NN!"NP!"NO!"NR!!!!-"Bz!!!!!"NN!"NN!"NN!"Ng!!!!!!!!!"NS!"NN!"NN!"NN!"MO!"Ey&"In!"NO!"NN!"NN!"NN!"NO!"Hl'"Hb!"NO!"NN!"NN!"NN!"NN!"Hu
'"Hk!"NN!"NN!"NN!"NN!"NN!"Hn+"Dj!"NO!"NN!"NN!"NN!"ML!"Ch-"Bl!"NS!"NN!"NN!"NO!"MK!"Af0"?k!"Na!"NO!"NN!"NO!"Nj!">e/"@Y!"Mu!"NO!"NN!"NN
!"Nv!">_3"<X#"Lx!"NN!"NN!"NN!"Nl*"2;@"/=,"Cn!"Nl!"Ml!"N`!"Ji/"@~!!!!!"N_!"Nv$">t4=""""Mh!"Nj!"Lt!!!!D")M$"Kr!"NN!"Ky0"&35":I'"HH'"Cd
("/iE"'K1"'5*"Cl!"Cs!"JX!"JW!"JV$"Gk!"Im!"Nb!"Nb!"Nb!"Na!"Lu!"Nc!"Nt!"Nf!"Nf3"8W!"/N!!!!!!!!!!!!!!!!!"N}0"=s!$:a!"N|!"Na!"Ne!"Ne!"Nt
/"@}!"=v!!!!!"NO!"NO!"NN!#Nb!!!!!!!!!"Nj!"NN!"NO!"NN!"NM)"Fv!"At!"NO!"NN!"NN!"NN!"NM&"Hp!"Di!"NO!"NN!"NN!"NN!"NN&"Ir!"Hk!"NN!"NN!"NN
!"NN!"NO&"Iq!"Gi!"NO!"NN!"NN!"NN!"NN+"Dt!"Gh!"NR!"NN!"NN!"NN!"NN-"Ap!"Cg!"NV!"NO!"NN!"NN!"NM0">c!"Ab!"Nc!"NO!"NN!"NO!"N_/"@i!">c!"Nw
!"NN!"NN!"NO!"M{4";U!#=H!"Ni!"NN!"NN!"NN$"KzA".>)23=!"Kp!"Mb!"MT!"Nk-"B}""A|!!!!!"Nl""Mo/"@|4f'A!!!!!!!!!!!!0"?X-"+B!"L^!"NS%"Jp("GL
'"DK6"9hG"&,!"NN6")F$"'K9".h$"Gl$"KV$"KW$"KX+"Dt!"Ma!"Nb!"Nb!"Nb%"Jn!"Mg!"Ne!"Nt!"Nf""Mt>"1O$"8V!"N}!!!!!!!!!!!!!!!!3"<q!">s!"Nt!"Ne
!"Ne!"Nb!"N}0"?v!"?}!"Nb!"NN!"NO!"NN!!!!!!!!!!!!!"MM!"NN!"NP!"NN!"Nj-"Bs!"Eu!"NM!"NN!"NN!"NN!"NO*"Eh!"Hq!"NO!"NN!"NN!"NN!"NO&"Ik!"Hr
!"NN!"NN!"NN!"NN$"DL&"Ii!"Hq!"MN!"NN!"NN!"NN!"NO&"Ii!"Cs!"MN!"NN!"NN!"NN!"NR+"Dg!"An!"NM!"NN!"NN!"NO!"NV-"Ba!">c!"N_!"NN!"NN!"NO!"Nd
0"?e!"?g!"Nz!"NO!"NN!"NN!"Nw/"@I!":U!"Jz!"NN!"NN!"NN!"Li323=!",<!"@}!"Nm!"NT!"Nc#"Lp!">|!"Lo!"NN!!!!,"@}!"8T!!!!!!!!!!!!3"8`""&-!"Il
!"NS""Mc8"(1!"8h!"GL""Cm8"/z#"'E7"'2""Cg!!!!$"Kw$"Kw$"Kv!!!!%"Jw!"Nq!"Np!"Np!!!!!!!!!!!!!!!!!!!!!!!!$"8x?"0l!!!!!"N|!"N}!"N~!!!!!">m
4";m!!!!!"Nz!"Nz!"Ny!"N~!!!!!!!!!#Nd!"NO!"NO!"NN!"No!"Bx0"?}!#Nf!"NN!"NN!"NN!!!!!!!!!!!!""MO!"NN!"NN!"NN!"NR!"Hn)"Fx!"NO!"NN!"NN!"NN
!"NO!"Hc&"Il!"NN!"NN!"NN!"NN!"NO!"Hj'"Ht!"NN!"NN!"NN!"NN!"NN!"Cj'"Gn!"NL!"NN!"NN!"NN!"NO!"Al+"Cg!"NL!"NO!"NN!"NN!"NS!">k-"Bf!"Nk!"NO
!"NN!"NO!"Na!"?X0"?f!"Nv!"NN!"NN!"NO!"Nu!":X/"@^!"Hm!"NN!"NN!"NN!"Jx!&*73"3<#"Lj!"Na!"Nl!"Nl!"?n,"At!"Nv!"N_!!!!!"?zI"%&!"Nu!"Nj!"Jh
!!!!7"+H""My!"NM!"Ix""&4$"De!"FJ!"8K+"3%+"8%+"8%+"8%+"8%+"8%$"#$!!!!!!!!!!!!!!!!!!!!!!!!."-h""$0!!!!!!!!!!!!-"-GA"%6%"6d!!!!!!!!!!!!
"".w!!!!5".H!!!!A",n4"'FE")9!!!!!!!!!!!!1"(=!!!!="'F,"(O!!!!#"B|,"8b="'7!!!!!!!!!!!!+"'@,"3@,"8L,"8M,"8L,"8M,"8L1"#$!!!!!!!!!!!!!!!!
!!!!!!!!!!!!2")6!!!!!!!!!!!!@"&O."-?#"0_'"Ev!!!!!!!!("3s!!!!C"+E!!!!4"1hD")C5"'7!!!!!!!!!!!!H"'?!!!!,":X$"@j!!!!!!!!="'v,"'8!!!!!!!!
!!!!="'@2"2A,"8M,"8L,"8M,"8L,"8LH"#$!!!!!!!!!!!!!!!!!!!!!!!!!!!!I"$>!!!!!!!!)"D~5"-@)"%K!!!!!!!!!!!!#"Ew?".S1"&0-"-V!!!!"",M4"'7!")B
!!!!!!!!!!!!6"(?!!!!+"'z!!!!!!!!*"Bm+"8U+"'A!!!!!!!!!!!!="'60"3%+"8%+"8%+"8%+"8%+"8%;"#$!!!!!!!!!!!!!!!!!!!!!!!!!!!!4"):!!!!!!!!5"-h
)"&84"-F!!!!!!!!!!!!!!!!4"3X!!!!!"+_!!!!*"1R"")93"'F!!!!!!!!!!!!!*&5!!!!*"9e+"@w!!!!:")Q+"'D<"'F!!!!!!!!!!!!+"'68"04'"9A8"01'"9O'"00
/"9O'"04/"9A+"Ag."-BI""")"-Y%"F~!"Jv!"Jw!"Fw!"De!!!!!"Np!"Np!"Np!"Jv!!!!!!!!!!!!!!!!!!!!!"3}4"3j!!!!!!!!!!!!!!!!!!!!!";w1">g!!!!!!!!
!!!!!!!!!!!!!!!!0"?}!!!!!"Ni!"Nj!"Nj!"Ni!"?j-"Bz!!!!!"Ni!"Ni!"Ni!"Ni!"B~!!!!!"Nn!"Ni!"Ni!"Ni!"Ni!"Ey&"Ir!"Nj!"Ni!"Ni!"Ni!"Ni!"Hl'"Hg
!"Nj!"Ni!"Ni!"Ni!"Ni!"Hu'"Ho!"Ni!"Ni!"Ni!"Ni!"Ni!"Hn+"Dn!"Nj!"Ni!"Ni!"Ni!"Ni!"Ch-"Bl!"Nl!"Ni!"Ni!"Ni!"Ni!"Af0"?c!"Mq!"Nj!"Ni!"Ni!"Nj
!">e/"@^!"M~!"Nj!"Ni!"Ni!"Nv!">_3"<X#"Lx!"Ni!"Ni!"Ni!"Nl*"2;@"/=,"Cq!"Nl!"Ml!"N`!"Ji9"6h!"Nt!"N_!"Nv$">t8?4(""Mh#"Lj!"Lt!!!!D"##$"CS
!"NN!"Ky0"&35":I'"HH'"Cc("/iE"'L2;""*"A=!"Cs!"JX!"JW!"JV$"Ck!"Im!"Nb!"Nb!"Nb!"Na!"Lv!"Nc!"Nt!"Nf!"Nf3"8W!"/N!!!!!!!!!!!!!!!!!"N}0"=s
!$:a!!!!!"Nz!"N~!"N~!"Nt/"@w!"=z!!!!!"Ni!"Ni!"Ni!"Ni,"Cu!!!!!!!!!"Ni!"Ni!"Ni!"Ni)"Fr!"At!"Nj!"Ni!"Ni!"Ni!"Ni&"Ip!"Dk!"Nj!"Ni!"Ni!"Ni
!"Ni&"Ir!"Ho!"Ni!"Ni!"Ni!"Ni!"Ni&"Iq!"Gn!"Nj!"Ni!"Ni!"Ni!"Ni+"Dt!"Gl!"Nk!"Ni!"Ni!"Ni!"Ni-"Bp!"C_!"Nq!"Nj!"Ni!"Ni!"Nj0"?c!"Ac!"Nz!"Nj
!"Ni!"Ni!"Nj/"@i!">c!!!!!"Ni!"Ni!"Ni!"M{4";U!#=H!"Nq!"Ni!"Ni!"Ni$"KyA".<)23=!"Kp!"Mt!"Mi!"Nk-"B}""AZ!!!!!"Nl""Mo/"@|*">G&"Ho!"N}!!!!
LT#&-"#$!"KS!"MS%"JoG"&-'"DK("GL6"9h#"Al4"-G$"""9"->$"Fl$"KW$"KW("GT*"Et!"L`!"Nb!"Nb!"Nb$"Ko!"Ng!"Ng!"Ns!"Ne!"Nw;"4U("3P!"N}!!!!!!!!
!!!!!!!!3"<q!"=f!"Ny!"N~!"N~!"N|!!!!0"?o!">|!!!!!"Ni!"Ni!"Ni!"Nu/"@y!!!!!"Nk!"Ni!"Ni!"Ni!"Nm,"Cr!"Eu!"Ni!"Ni!"Ni!"Ni!"Nj*"Ek!"Hp!"Ni
!"Ni!"Ni!"Ni!"Nj&"Io!"Gq!"Ni!"Ni!"Ni!"Ni!"Ni&"In!"Gq!"Ni!"Ni!"Ni!"Ni!"Nj&"Il!"Cs!"Ni!"Ni!"Ni!"Ni!"Nm+"Dj!"Ab!"Nj!"Ni!"Ni!"Nj!"Nq-"Bc
!">e!"Nj!"Ni!"Ni!"Nj!"Nz0"?e!"?i!"N~!"Ni!"Ni!"Ni!!!!/"@H!";V!"Ky!"Ni!"Ni!"Ni!"Lq352:!"-?!"B|!"Nk!"Ni!"N|$"Kp!"5f!"Lu!#7i!!!!-">}'"""
!!!!!!!!!!!!5`&$("#$("Cl!"NP#"Lj9"&.!"9i!"GK%"CL8"/z#"'D<"##$"AC!!!!$"Kw$"Kw$"Kq("Cj%"Jw!"Nq!"Np!"Np!!!!!!!!!!!!!!!!!!!!!!!!$"8x?"0l
!!!!!!!!!!!!!!!!!!!!!">m4";m!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#Nt!"Nj!"Nj!"Ni!"Nu!"Be0"?}!!!!!"Ni!"Ni!"Ni!"Nt!"Eu!!!!!"Ni!"Ni!"Ni!"Ni!"Nm
!"Hr)"Fx!"Ni!"Ni!"Ni!"Ni!"Nj!"Hg&"Il!"Ni!"Ni!"Ni!"Ni!"Nj!"Ho'"Ht!"Ni!"Ni!"Ni!"Ni!"Ni!"Cn'"Hn!"Ni!"Ni!"Ni!"Ni!"Nj!"Al+"Dg!"Ni!"Ni!"Ni
!"Ni!"Nm!">k-"B`!"Nm!"Ni!"Ni!"Nj!"Nq!"?X0"?f!"Nv!"Ni!"Ni!"Nj!"N}!":X/"@^!"Lm!"Ni!"Ni!"Ni!"Jx!**33"3<#"Lj!"Na!"Nl!"Nl!"?n,"Ad!"Ni!"N_
!!!!!"?z$"""!"Hu!"Nj!"Jh71""?"#"#"L^!"NM!"Ix""&4$"De!"FI!"8K+"4%+"8%+"8%+"8&+"8&+"8&$"$%!!!!!!!!!!!!!!!!!!!!!!!!/".j%"(C!!!!,"1W!!!!
."-HB"%6!"=w!!!!!!!!!!!!!!!!";9r6"'2!!!!G"'H5"&FE")9!!!!!!!!!!!!3"#"!!!!>"(F-"+Z!!!!!!!!-"8d="(9!!!!!!!!!!!!,"&A,"4B,"8K,"8K,"8L,"8L
,"8L1"$%!!!!!!!!!!!!!!!!!!!!!!!!%"C~+"2M!!!!$"(c!!!!A"&M/",=%"2l+";q!!!!!!!!!!!!!!!!I"%0!!!!5"*ED"*D6"&6!!!!!!!!!!!!J"#$!!!!-"9X!$Ew
!!!!!!!!>"(s-"&8!!!!!!!!!!!!>"'>0"4C,"8L,"8L,"8L,"8L,"8LG"$%!!!!!!!!!!!!!!!!!!!!!!!!!!!!B"(g!!!!2"1K("C~4"-@("%K!!!!!!!!!!!!)";o:"0e
0"""2"'9!!!!!"'84"&7!")A!!!!!!!!!!!!9"#$!!!!)"(w!!!!!!!!)"Fy*"8U*"(B!!!!!!!!!!!!="&6/"4&+"8&+"8&+"8&+"8&+"8&:"$%L"#$!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!2"/j("&84"-F!!!!!!!!!!!!0"$%2":nF"##!"+_!!!!0"*;!"*;3"'F!!!!#"8g!!!!!#+Q!!!!)"9fJ"$1!!!!:")Q+"'D<"'F!!!!!!!!!!!!
+"'68"04'"9A8"01'"9O'"00/"9O'"04/"9A!!!!!!!!!!!!9"&G$"AC4";i$"Kw$"Kl&"If("Cj+"Dq!"Nq!"Np!"Np!!!!!!!!!!!!!!!!!!!!!!!!$"8xE"*:!!!!!!!!
!!!!!!!!!!!!!">m4";c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nr!"Ni!"Ni!"Nh!"Nt!"Be0"?{!!!!!"Nh!"Nh!"Nh!"Ns!"Et!!!!!"Nh!"Nh!"Nh!"Nh!"Nl!"Hq)"Fx
!"Nh!"Nh!"Nh!"Nh!"Ni!"Cf&"Il!"Nh!"Nh!"Nh!"Nh!"Ni!"Hd'"Ht!"Nh!"Nh!"Nh!"Nh!"Nh!"Cb'"Hn!"Nh!"Nh!"Nh!"Nh!"Ni!"Aa+"Dg!"Nh!"Nh!"Nh!"Nh!"Nl
!">k-"B`!"Nk!"Nh!"Nh!"Ni!"Np!"?X0"?f!"Nm!"Nh!"Nh!"Ni!"N|!":X/"@^!"Lg!"Nh!"Nh!"Nh!"Jx!**33"3<#"Kj!"Na!"Nl!"Nl!"?m,"Ad!"Ni!"N_!!!!!"?z
$"""!"Hu!"Nj!"Fh71""?"###"K^!"NN!"9@""+H$"De!"FI!"05""Hl4"0H$"""9"->$"@H$"KW&"IR("GO*"Et!"GR!"Nb!"Nb!"Nb$"Ko!"Ng!"Ng!"Ns!"Ne!"Nw;"4U
."-7!"N}!!!!!!!!!!!!!!!!3"<q!"=f!"Ns!"N}!"N}!"N{!!!!0"?o!">z!!!!!"Nh!"Nh!"Nh!"Nt/"@y!!!!!"Nj!"Nh!"Nh!"Nh!"Nl,"Cr!"Et!"Nh!"Nh!"Nh!"Nh
!"Ni*"Ej!"Hp!"Nh!"Nh!"Nh!"Nh!"Ni&"Id!"Gq!"Nh!"Nh!"Nh!"Nh!"Nh+"Db!"Gq!"Nh!"Nh!"Nh!"Nh!"Ni&"Ia!"Cs!"Nh!"Nh!"Nh!"Nh!"Nl+"Di!"Ab!"Ni!"Nh
!"Nh!"Ni!"Np-"Bb!">e!"Nj!"Nh!"Nh!"Ni!"Ny0"?e!"?i!"Nj!"Nh!"Nh!"Nh!!!!/"@H!";V!"Kx!"Nh!"Nh!"Nh!"Lp352:!"-?!"B|!"Nk!"Nh!"N{$"Kp!"5f!"Lu
!#7i!!!!-">}'"32!!!!!!!!""Mp5`&$("#$("Cl!"NP("GV9"4>!"9i!"GL5"355":t!!!!!!Oa#!Ob!!!!)"Dh("3CI""")"-Y+"@g!"Jv!"Hw!"Fl!"De'"Hw!"Np!"Np
!"Np!"Jv!!!!!!!!!!!!!!!!!!!!!"3}4&-:!!!!!!!!!!!!!!!!!!!!!";v1">Y!!!!!!!!!!!!!!!!!!!!!!!!0"?}!!!!!"Nh!"Ni!"Ni!"Nh!"?j-"Bz!!!!!"Nh!"Nh
!"Nh!"Nh!"B~!!!!!"Nm!"Nh!"Nh!"Nh!"Nh!"Ey&"Iq!"Ni!"Nh!"Nh!"Nh!"Nh!"He'"Hf!"Ni!"Nh!"Nh!"Nh!"Nh!"Ck'"Hn!"Nh!"Nh!"Nh!"Nh!"Nh!"Hd+"Dm!"Ni
!"Nh!"Nh!"Nh!"Nh!"C`-"Bk!"Nk!"Nh!"Nh!"Nh!"Nh!"Af0"?c!"Np!"Ni!"Nh!"Nh!"Nj!">e/"@Y!"My!"Ni!"Nh!"Nh!"Nv!">_3"<X#"Lm!"Nh!"Nh!"Nh!"Nl*"2;
@"/=,"Cq!"Nl!"Ml!"N`!"Ji9"6h!"Nt!"N_!"Nv$">t@0/=""Mh#"Lj!"Lt6"""D"##$"CS!"NN!"FR/"'45":I'"HH'"32!!!!!!!!!!!!!!!!!!!!%"2j>"/k2;""*"@=
!":U!"JX!"JW!"HQ$"Ck!"Cc!"Nb!"Nb!"Nb!"Na!"Gv!"Nc!"Nt!"Nf!"Nf3"8W!"*7!!!!!!!!!!!!!!!!!"N}0"=s!$:a!!!!!"Ny!"N}!"N}!"Nt/"@w!"=t!!!!!"Nh
!"Nh!"Nh!"Nh,"Cu!!!!!!!!!"Nh!"Nh!"Nh!"Nh)"Fr!"At!"Ni!"Nh!"Nh!"Nh!"Nh&"Ip!"Dj!"Ni!"Nh!"Nh!"Nh!"Nh+"Dh!"Hn!"Nh!"Nh!"Nh!"Nh!"Nh&"IZ!"Gm
!"Ni!"Nh!"Nh!"Nh!"Nh+"Dl!"Gk!"Nj!"Nh!"Nh!"Nh!"Nh-"Bp!"C^!"Np!"Ni!"Nh!"Nh!"Ni0"?c!"Ab!"Ny!"Ni!"Nh!"Nh!"Ni/"@i!">c!"Nn!"Nh!"Nh!"Nh!"M{
4";U!#=H!"Np!"Nh!"Nh!"Nh$"KyA".<)23=!"Kp!"Ms!"Mh!"Nk-"B}""A^!!!!!"Nl""Mo/"@|3#5B&"Ho!"N}!!!!L"#&-"#$!"KS!"MS5":oC"+C'"DK("GL>"18%"=m
0"@Z""Mf""Dm!"Bw,"Aq5";b$"Md1"?fD"G{4"0S*":{+"38*";>1"3R+":s+"07+"0T+":{1"38*";>+"3R*":s4"08!"Ct*"?i$">j7"Fv("Bd,"@n("AA(!AB("AA(!AB
&"AA&!AB&"AA&!AB'#BC&#BC$#GA&#G;'!CE,!=="!KC*!@?'!FA$$J8"!L=$$@:('>9!!!!!!!!!!!!!!!!1"3A+":N+"9M+":N+"9M+":SH"#%5"##!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!4"/{!!!!5".C)"%K!!!!!!!!!!!!C"%$<"1c0"'<-"-V!!!!!"/W4"'8!")B!!!!8"7}!!!!4"/U!!!!*"(}7"#1!!!!*"Bm+"8U+"'A!!!!!!!!!!!!
="'6!!!!!!!!!!!!!!!!*"4%*":%*":%*":&*":%*":&!"&%7"$%!!!!!!!!!!!!!!!!!!!!."-h!!!!!!!!!!!!!!!!&(4^A"%6%"6d!!!!!!!!'"$#!!!!!!!!5".H!!!!
!!!!4"'GE")9!!!!!"6h!!!!,"/U!!!!="(G5"#/!!!!#"B|,"8b="'7!!!!!!!!!!!!+"'@!!!!!!!!!!!!!!!!+"4A+":N+"9M+":N+"9M+":N0"$$!###!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!C",|!!!!@"&V."-?#"0_!!!!!!!!;"$%!!!!!!!!C"+E!!!!!!!!D"*E5"'7!!!!!!!!!!!!C",U!!!!*"<^!"#2!!!!!!!!="'v,"'8!!!!!!!!
!!!!="'@!!!!!!!!!!!!!!!!/"9A'"04'"00/"9O8"04'"9A8"01'"9O!!!!+"'d@"&&D"(>2"1w!!!!>"1L!!!!("G`!!!!,":65":m!!!!!"HG!"La,"<)6"0T!!!!!!!!
&"ID$"EA!!!!!!!!!!!!!"HH3",t!!!!!!!!!!!!!!!!%"6-!!!!+"1o!!!!!!!!!!!!#"Ar!!!!!!!!*":)!!!!!!!!*":(3")t!!!!!!!!!!!!!!!!!!!!!"->!!!!@"/A
!!!!6"9S!!!!6"#$)"BW0"73*"5/&">P'(CD%(CD,"6T,"5L,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T
,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T,&4f)!<f0$7h,#:f+'5e*'6f&&;g-#7f*'4e/'4f,!>f("AA&"AA%!Hy"!Hy""HY%"HY#"IL
!!!!!!!!!!!!!!!!<"RX%1J^#!Dp<"RX<#RW<"RX<"RX#!Dp#!Dp#!Dp#!Dp!"RX!1J^)!Dp!"RX!#RW!"RX!"RX)!Dp)!Dp)!Dp)!Dp(';>+.<>!!!!!!!!*090).;1!!!!
!"NQ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NQ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!."30.!31!6:e!#:h-!3G/!2G.0140014!"8q6"8q
!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q.'3E!#Mr!#Mr
!(Mm!(Mm!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
;!-:;!-:;!-:;!-:'!-:'!-:'!-:'!-:!(Mm!(Mm!#Mr!#Mr!#Mr!#Mr0#:>&#9>/#:>&#:>&!C@&!C@!FMh!1M}!!!!!!!!&&A@&"AA'%Gw!%Gw%$IM!$IM$#JN!#JN'"GW
!"GW)!BE$!BE)!BE$!BE1!:E$!:E(!CE$!CE-!>E$!>E%%Eg%%Eg%%Eg%!Ek%$Eh%%Eg%%Eg%%Eg%$Eh%#Ei%!Ek%%Eg%%Eg%%Eg%%Eg%%Eg%%Eg%$Eh)"=I!!Jl!!Il!$Hh
%!Il%!Il&$Hh'!Ce!!Il!(Cd%!Ce%!Il+(Cd#!Gj!!Il!'Ge%!Gj%!Il''Ge!!Il!!Il!!Il!!Il!!Il!!Il%!Il%!Il%!Il%!Il%!Il%!Il!!Il!!Il!!Il!!Il!!Il!!Il
%!Il%!Il%!Il%!Il%!Il%!Il!!Il!!Il!!Il!!Il!!Il!!Il%!Il%!Il%!Il%!Il%!Il%!Il-!Iw+#Ku+'Kq++Km,+Lm-!Mw-!Mw,!Lw#!Kw!#Ku!'Kq!+Km!+Lm!!Mw!!Mw
!!Lw&!CK*$;F*$;F*$;F+-=?&!Ca*$;F*$;F!!!!!!!!*";f*!;g*!;f*!;f*!;f*#;c*!;c*";c*!;d*";d*!;f*";c('<>+!Kw!!Kw5!&35!&35!&34!);4!);4!);!!!!
!!!!!!!!23+}!!!!!!!!!!!!!!!!!!!!!!!!!"Mg!"<g2"<g23+S!"MP!"<P2"<P23+?!!!!!!!!!"?I!!!!/"?I!"<C2"<C!"MC23+2!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"ML!"ML!"Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS
!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!"Md!!QR!!QT!"QF!!Qc!"QS!"QS!"QS!"PT!"PR!!Qc!!QT!!QC!!Qc!!QT!!QF""Kw$-Dm'!Fq!!!!!!!!
!!!!!!!!!!!!!!!!23+}!!!!!!!!!!!!!!!!!!!!!!!!!"Mg!"<g2"<g23+S!"MZ!"<Z2"<Z2)+I!!!!!!!!!"?I!!!!/"?I!#<B2#<B!#MB24+1!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"ML!"ML!#Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md
!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!#Md!"OM!"MY!"PB!!PQ!"NP!"LB!"OZ!!OM!"PM!"PM!"PO!"ON!"PM"!Na!"PB!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!23+}!!!!!"?I!!!!/"?I!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM""@:!!MM!!MM!!MM
!!MM!3MU!3MU!3MU!3MU!3MU!3MU!3MU!3MU!3MU!3MU!3MU!3MU!3MU#%Hi++79!!MM!(MX!!!!("`^6"`^!"MG!"MG!"MP!"<P2"<P23+?23+},"6T,"6T,"6T,"6T!!MM
!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Lv!4Lc!4Lc!4Lc!4Lc!3Ld!4Lc!4Lc!4Lc!$Lc!$Lc!$Lc!$Lc!!Lv!4Lc!4Lc!4Lc!4Lc!$Lc!$Lc!$Lc!$Lc
!!Lc!!Lc!!Lc!!Lc!!Lt!8Lg!NFN!)Lv!?L`'NFN!8Lg!?L`!)Lv!2MH!2MH!2PI!2PI.$@S!$@S$2JE!2JE9!0R&!0R9!0R&!0R##55##55-(9<'(:<!!Ln!!Ln)!Ab)!Ab
)!Ab)!Ab)!Ab)!Ab)!Ab)!Ab)!Ab)!Ab#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV
$!GV$!GV$!GV$!GV$!GV+"950%.E0%.E!!!!0+0?9!2?&">>'.=q'.=q',=s')=v''=x%(E`%(E`%(E`!!!!!!!!!!!!!!!!!!!!!!!!&#HF"&DG"#HF*&CF!!!!!!!!""II
!"KH")EI""IJ"#KH)*DH!!!!!!!!!!!!!!!!""LG'"Hs!"Ht!!!!$"Ig!"I_!%L;+"DW)"AU3"<K!"BM+%9@""J=!"8@#"LL!"MK6"9J!4K9#"J=6"9@!"KL!"NK!"8J#4K9
""J=!"8@#"LL!"MK6"9J!4K9#"J=6"9@!"KL!"NK!"8J#4K9""J=!"8@#"LL!"MK6"9J!4K9#"J=6"9@!"KL!"NK!"8J#4K90">t!!!!$#Ky!"Au!!!!!"?v!"Kz!!!!!!!!
."Av!!!!!!!!!!!!!!!!!!!!!!!!)*<7!!!!!!!!'!?b!!UQ!!!!'"Ho!"Nu!"Gm("GS!"KK1!>Y!!Nl!!AZ!!!!%"EE*"Ye.#Pb8"6z5"8n.#Pb.#Pb.#Pb.#Pb.#Pb.#Pb
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!UQ!!UQ!!UQ!!UQ!"6z""8n"!Gn"!Gj"!Gb"!G^'!Ar'!Ar'!Ar'!Ar'!Ar'!Ar'!Ar'!Ar'/Ad+":H.*38'"AF,%:@!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!Fn%!Fj%!Fb%!F^"!G^%!F^!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM
!!MM!!MM%"Da+"C_&"Da!"C_!!!!!!!!,):<6!8@!!7@!"M>2!<L!!M;!"<FE")-2!*'3")'!")+0">=."@=0!><1!==!">=!"<=!!<;!!==!!ML!!ML!!ML!!ML("?T("?T
("?T("?T("?T("?T("?T("?T("?T+)Ct!!!!!+Cr!!^r5!^r!!KQ!!KQ!!KK!!KK<!HU!!HU<!HU!!HU,!:y!!!!*!:y!!!!#"Il#"Il#$Ro""LL!"JR""MN!"MO""MN!"MU
""MN!"MO$"KL!"MW""LL%"JR!"MN""MO!"MN""MU!"MN""MO!"KL""MW8!3u$!3u8!3u$!3u8!3u$!3u8!3u$!3u8!3u$!3u8!3u$!3u!6M^%!Is!!Is!EM;!6M^!!Is%!Is
!EM;"!LV!"Ib""MO!"MO""MZ!"Mf""MO!"MO""MZ!"Mf%"JU!"MM"!LV&"Ib!"MO""MO!"MZ""Mf!"MO""MO!"MZ""Mf!"JU""MM"'RH%'RH#&UD!&UD!+Ry!'R}!&R~!!!!
!!!!!'R}!&R~!!!!!!!!/38H!!!!"+Ry"'R}"&R~!!!!!!!!"'R}"&R~!!!!!!!!.38H"2Pr"2Pr"2Pr"2Pr"2Pr%3Lo$2Pr$2Pr$2Pr$2Pr$2Pr%3Lo$2M^!2M^#2Lr#2Lr
!%Mg&;Hd!;Gd!QMK,C@@/9FG,0JI()NH<!::3)Hf*)Hf!!!!!!!!!"JX!!NW!!!!!!!!0)Pf%)Pf!!!!!!!!!!!!!!!!/!>C#!=C7$7C!$7C.";P&";P("PQ.!=B+!Wa!"PQ
$!=B!!Wa&!NL2%BJ%1DC/+AI!'<H!!MJ(!D=!!!!!!!!!!!!!!!!"'K8!!MM++CC+698!+CC!+89!!CC+!98+!CC6+89!/M?!!?M!!M?/!?M,.;N'"A`'"A`'"A`'"A`!!MM
!!MM!!MM!!MM'!GS!+My!&M~!!!!!!!!!-Mx!(M}!!!!!!!!!,Mm!&Ms!!Mx!!Mx&-Mg&+Mi"$Vp!!Ws'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`
'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`)!=J.";P&";P!!OO!!OO!!OO!!OO!!OO!!OO!!OO!!OO/,171,-73,*7,,77/,17,,77--55
,,77!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"<J(!@P'!@P!!!!!!!!!!QQ"!PJ1$AM$*NH)@A2!*NH!$AM!!PJ'!E5!!QQ!!PJ!$AM!*NH)@A2$*NH1$AM"!PJ'!E5!!QQ
+!B4&!A4%!MF!!QJ!!LF!!QQ!!QQ!!QQ!!IL!!QQ!'6C!!QQ!#KO!(OJ)!IM;&7E!!QQ'"KP!!QQ"(PJ!"QP'8K:!8K:!!QQ!!QQ&!B4,!A4!!MF!!QJ&!LF!!QQ!!QQ!!QQ
)!IL!!QQ<'6C!!QQ'#KO#(OJ!!IM!&7E!!QQ!"KP!!QQ!(PJ!"QP!8K:'8K:!!QQ$$383$83!,Mx!/Mv!.Mk&/Me-!AV!!AV5"(*,!=='!==!!!!!!!!!%Mv!!!!",KQ&$;P
,$;P'#<^)$<^!!!!,$7k,$7k,$7k,$7k#!@E!!!!!!!!!%Mv!!!!!!!!!!!!!!!!)#=T'#=T(!=a("=a*&:@*":a!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
%%EX%#DX&$DX#'HY#'HY%#FY%(EX'$AR'$AR'$AR'$AR'$AR'$AR'$AR'$AR'$AR2#*,7%&62%&6/')47')4!!!!!!!!!$My!!!!!!!!!!!!!!!!!!!!!!!!!CLe!$Mr#$KY
"CLe!$Mr!$KY"4L^("GB!!OK!!!!!$My!!!!!!!!($<A*$:A)%;@)$;A+$<A+$:A+%;@+$;A'!GQ!!GQ"!ew7!ew9"2G$"2G8"2G%"2G6!1N(!1N*):<+):<!!OP+!OP+'9|
+'9|+'9|+)9z10,-20,-!$G:'$G:0./00./0'%FE"%FE!%GV$'DT!%GT#"J?!!M=!!M=#"KA!$Mr!$Mr)!EF)!EF%"HA(%>8!#L<!!!!!#M=%"IG!#L<#!EL'!EL'!EL#!EL
31)-31)-31)-31)-31)-31)-!!!!!!!!4$'H,!5g.!5g"!LS!!LS!!!!+"ah!"ah"">@"">@"">@"">@"">@"">@"">@"">@"+Pc!+Pc$5GR$5GR!6M^!6M^!6M^!6M^(0Dv
!!!!!!!!!!!!!!!!!!!!#0Dv!!!!!!!!!!!!!!!!!!!!*(9>-(9>!!Yz!!Yz!!Yz!!Yz!!Yz!!Yz00000//0(!?Q!!Yz3!Yz%!DL)":Z.,49!!dd!!dd"">@!#Kp$$JY&"Hm
&"Hm&"Hm&"Hm$#Jp!!M_!"Hm!"Hm!"Hm!"Hm3!Yz3!Yz3!Yz3!Yz3!Yz3!Yz.*49!!!!8!Xg?!eoN&tkA!he7'_X7$_T.*49!!!!'!Xg"!eo"&tk!!he"'_X"$_T&!FB#!FB
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#!FW#!FW#!FW!!'':NFS$!yU!&|n!2zn"@{w!!!!!!!!!!!!!!!!!!!!.%2B&!DQ%!DQ#!Yi
,!7N!!G>!!x@$#++$$++$%++!!x}!!v}!)vu#3tk"!JK!!z}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!x}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&">>!"NM!"NM!"NM
!"NM!"NM!"NM!"MK!"MK!"NM!"NM!"NM!"NM!"NM!"NM!"MK!"ML!"MO!"MO!"MO!"MM""ML!"NL!"NL!"NL!"LL!"NM!"NM!"NM!"NM!"NM!"NM!"MK!"MK!"NN!"NN!"NN
!"NM!"NM!"NM!"MK!"MM!"MN!"MN!"MN!"LL""ML""MK""MK""MK""LK"!L^!!L^+"5:!(Om!(Om!&Oo!&Oo!&Oo!(Om!&Oo!(Om!(Om!&Oo!&Oo!&Oo!(Om!&Oo,#8A+#8A
!!MX!!MX!!MX!!MX!!MX!!MX!!MX!!MX!!MX!!MX!BM`!=Me!=Me!=Me!<Mf!;Mg!7Mk!2Mp!,Mv!*Mx!'M{!!!!#$nW!!MG!!BK.!<I#!@E$)I9(!DD(!@O&(H;!!!!!!!!
!!!!!!!!!!!!!!!!!!MZ!!Mj!!MX!!Ma5!9P$!JP&!HY%!Id"!KJ!!LZ!!IP!!MT!!>P!!M_!!MB!!Mq!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Mp
!!Ms!!Mk!!Mc&!HZ!!Mi#!Kr!!Mg!!MQ!2M<!!HR!!Md!!Mf!!Ma!!Mp!!9a!!Mp!!!!$!Jq!!MP!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,(;V
-#=d+*;V'$<e&7Ml&5Nn&0Os&-Sv#)Vz!9Mj!7Ml!2Mq!+Mx!&M}!9Mj!7Ml!3Mp!/Mt!*My!1Mr!0Ms!+Mx!'M|!!!!'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`
'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`+.:5)!>V)!>V)!>V)!>V!!WR!!WR!!WR!!WR!!WR!!WR
!!WR!!WR)(;<,)::!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!LM!!LM!!LM!!LM!!LM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
*(fQ""<8""BB""GB""KB!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%#++##++$",,#",,$#*+-!6@,!6@#"IQ#"IQ6"8t!!6v
""KX#"IN$"GV!"IG%"HR""^x3"^x""^x3"^x!!!!*!<_'!D_%"aV!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
%?BT!/Kg#$Jr%?ET!6M`!0Mf(?BT#/Jg"$Jr%?ET!6M`!0Mf!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"EU!!!!'!6G-"3G'!CJ.!5b&"bQ""IE
""KW-"NR'"NY&"aQ#"JQ-"?C/"2/."2/-!2T!!Ms!!Ms(!@K'!@K"!Nj"!Nj"!Nj"!Nj"!Nj"!Nj"!Nj"!Nj!!MB("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T
("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T
"">@"">@"">@"">@"">B"">B"">B"">B"">@"">@"">@"">@#"HA!!!!#"HA#"HA#"HA#"HA''@A('@A'"B@&"B@!!!!!!!!!!!!!!!!!!!!*5v|!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MI!!MN$!><-!><%!894!89(2>*)2:,'1@-
%1E-)2=*$+G8%1D-#)I<)+=8'2A,&1C,*2<*()?<(*?;'*C:%+D8()>:&!BJ)+=;)*=;'+A8$+G8'+A8'+A8!)M:&+C8$+G8()?=$2G,%$CG$*G:'+A8!!!!!!!!+#;`-$>A
$$>A(%@='%@=!!MM!!MM!!MM&'D9)*=9&(B9'(A8)%<@&!CD+":D"'K>((>7%#E@,'6='!@@-!6L#!IL-!6O)"=G4"8`#"8`4"8`#"8`!!!!!!!!&"GF""GG0!.@.!2>0!.=
0!/@0"/;0#.;0'/7#"N4#"L4#"K4!!Wx!!Wx!!Wx!!Wx!!Wx"3Fb-,12"3Fb'3Fb'3Fb!!!!!!!!!!!!!!!!(&??(*??(*??))??"(Lx"-Ls))Lw)-Ls.(Yo."Ku"(Yo0"Ku
),<7.!2N!!!!!!!!!!!!!!!!)!h~1'0>"!Zv"!Zv"!Zv"!Zv"!Zv"!Zv"!Zv"!Zv?!Zv?!Zv?!Zv?!Zv?!Zv?!Zv?!Zv?!Zv'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`
'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!WR!!WR
!!WR!!WR!!WR!!WR!!WR!!WR,/Mu,.Mv,.Mv)&U~!!!!(BOb'AQc%;Ui"3Zq"+_y,3Mq,2Mr)/Su$)_{"&d~,7Ml,6Mm,/Ot'-Xv"&d}(!<=-"<<%!Hx%!Hx%!Hx%!Hx"!Hx
"!Hx"!Hx"!Hx!!LP+#8R+)7>-)7>*%<=*%<=.!2N!!T~!!T~!!T~!!T~!!T~!!T~!!T~("T~("T~("T~("T~("T~("T~("T~)'=?)%=A)&=@)&=@-27/+29/)2;/$%Ef/*5;
+*5;.11,011,+27/+29/+2;/.05323)+,0530&/B0&/B/#1<.#1<-!Jy'!Pz.!Jy.!Pz-!Jy'!Pz.!Jy.!Pz#!Hd"!Hv"!Hv"!Hv"!Hv$!Iv$!Iv$!Iv$!Iv!!:s!!!!#!Mq
!!!!!!!!!!!!!!!!!!Mq!!!!6!:s!!!!!!!!!!!!!!!!(!+3(!+3<!+3<!+30'.?1(.=(!^g!!Yp*!Yq!!Ze)!Ue!!Uf!!!!!!!!&!Di$!Di#&JC1$=DDc8?2a96"Q<9&C9:
-6885,6;A$6=T-28`770mD,6dV26Re92*'S9!&U9!!Mq!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$!6a5!6a$!6a5!6a$!6a5!6a$!6a5!6a$!6a
5!6a$!6a5!6a!!!!!!!!$<hi!!!!!!!!!!!!!!!!!!!!$'h~/!/_!!OZ+!OZ!!!!!!!!"3Be,,<n'"EN$"EN'!EN$!EN'"EN$"EM$!EN'"EN3*(6%3D;!&<D%%II!!HI2%<E
$!E;!%II!!MM$!JI&3D;2&<D!%II&!HI!%<E&!E;%%II!!MM!!JI=!^b!"^b)#>?)#>?0(1</(1<.016.0660.16+.66*4Cf'.:h+!Aq%(E9"!Dq&&E9),=:*,>:*-97*.<2
-+88++88""H>'$><"!KB!!!!'1Cj'1Cj$2JH!3JH#2EE&0EE#1DJ(1DJ-"@@""@@E"RT""RT-"@@""@@F#QR"#QR0,06-)5<!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM(!;i,!;i!#M@!$O9"!XD)/>1!!RB"#V5*/;1**=6(+<9!!P8&*C6(->7"(J8"&O8""T=!!S9&,D8!(Q3&-D3*"6F!!cy+!SE
"!LD'+C9!!ND&-E6'%D>&"PG'!QO*+=7)%A?!"M<),C:"$h@(&A@)(B;)"M@-!UH))>=!!XP!!bq,.75!"cP'!`T$!c_!!i_''oU%!~Q$!GO#!s_&/D1!!!!,#8A+#8A""K>
"">@"">@"">@"">@,"6T,"6T,"6T,"6T,"6T,"6T,"6T,"6T($?D($?D%!DH&!DH(!?u(!?u(!?u(!?u(!?u(!?u(!?u(!?u(!?u(!?u.!:^.!:^.!:^.!:^.!:^*!?b*!?b
*!?b*!?b*!?b.!9W.!9W.!9W.!9W.!9W'!:^'!:^'!:^'!:^'!:^&!?b&!?b&!?b&!?b&!?b(!9W(!9W(!9W(!9W(!9W!!!!!!!!!!!!!!!!!!!!!!H{!!!!!!!!!!!!!!!!
!!!!!!!!!!!!&!H{!!!!!!!!+!Ac#!Ac/!.<!+Am7*7d<!.<2!.<-+Am!*7d%!.<!%L=($?>0.03!2Mc!!Ht!2Mc&!Ht"(Jl"*Jj#(Jl#*Jj""O~""O~""O~""O~!:d`!:t_
3:d`#:t_'!^h##_q*#_r!!^h!!O_"!KN"!KN!!O_!!!!!!!!!!!!!!!!,+88,+88,+88,+883+*5).=1).A--06-/0/-00.-00.-,!BB.#884"(35"9l7"5g$"4g!"9l2"<t
!"Kg$"Jg!"=u&DHO!DFB*DDB!CIQ*,<5*,<5),<5),<5#!FE#!FE%!FE%!FE.*3:+'6?-05/$(G>-!QQ!!RR!!OJ!!OZ/#AK!!OO!!OO%"KL!!IO!!OO$&LH!$4D!#LK'9D5
!!QQ.!RR!!OJ!!OZ!#AK!!OO!!OO!"KL'!IO!!OO!&LH<$4D$#LK$9D53!=N"!N`!3I;!!OO!!OO!%LI3!=H!!OO!"FL!!LA!!OO!!MO!(7D.#F@!!OD!!=N!!N`'3I;!!OO
!!OO$%LI!!=H!!OO*"FL8!LA!!OO#!MO9(7D!#F@!!OD-)6;-)6;'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`
'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`'"A`!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!WR!!WR!!WR!!WR!!WR!!WR!!WR!!WR,2Mr,1Ms)0St$)_{#&d~
,7Mm+5Oo+/Tu))Z{!!!!,:Mj,9Mk(1Ws$.av#)d{,4Mp,3Mq,,Mx,(M|!!!!2!4R2!4R)!4R)!4R*"<Y*"<Y2!2O2!2O+!2O+!2O1!5O1!5O)!5O)!5O""Ka"";a2";a2!+X
!!Mf!":c#":c!!W|!":c>!;d!!Mf!!|f!!Mf!!U{4":c!":c4":c!":c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JW
!!JW*!JW*!JW(!@T(!@T-.54!!!!3(*?)!@O%!AO&!Gb"!Gb."3G!!Oq!!Oq!!!!!!!!-!AV!!MO!!AV!!WZ!!WZ!!WZ!!WZ!!WZ!!WZ!!WZ!!!!!!!!!!8B!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!6!8B!!!!!!!!!!!!!!!!!!!!!!!!!!!!#!UW#!UW!!Zg!!Zg,"6J,"6J($EE"$EE$!HK#!HK$!GK$!GK"!HJ$!IJ#!HJ%!HJ#!FJ&!FJ$!FK
%!FK#!HL$!HL$!FJ%!FJ!!_@(!_@!!_A(!_A'!hD#!hD!!!!-!IU!!IU,!Np!!Wp!!Wp!!Wp!!Np#!Wp#!Wp#!Wp!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!(!A_&!A_-!do!!do2:BB;:BB!!!!!!!!!!!!!!!!!!!!!!!!#!PP!!!!!!!!"%On0#On&!Hp!!Hp!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM"!Kw"!Kw-!8k-!9k*!8k)!9k/!3</!3</#4C/"4D/"3D/#4C/"3D.#4C."4D/"3D.#4C/"3D/$290$29/$290$29!!MM%!CC/!2B0!2B!!!!!!!!%!Ef%!Ef%!Em'!AH
%"BI""Kq""Kq&!Fb&!Fb&!Fb&!Fb&!Fb&!Fb"!Fb"!Fb"!Fb"!Fb"!Fb"!Fb!!!!#"LF)"D6!#FJ("GK!"NM!"NM""D6(#GJ!"NM!"NM!"NM!"KF#(LE!"NM!"NM!"NM!"FK
)8D5!"NK!(KE"8D5!'1?='2?!!!!!!!!("?2""MG1">J!"LG!!!!!!!!&!CH/!1//#1-/&1*/%1+/#1-!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!%$EG%!@K%$EG+!@K&!?R*!?R"!Vc!!Vc!"NM"'MF!"=J!'LF(<?1"!KM"!KM"!KM"!KM"!KM"">@"">@"">@"">@"">@"">@"">@"">@
,$B|!$C{"!Kc"!Kc!!w|$!w|)!MT!!MT)!MT!!MT)!MT!!MT)!MT!!MT%!Da&!Da%!Da&!Da%!Da&!Da%!Da&!Da/%4A.%4A!"Mf!"Mf!!!!!!!!!!!!!!!!!!!!,!8M*!8M
!!MM!!MM!!MM0!>M!!MM!!?M!#MK!!MM#!KM!!MM!!MM!!MM!!Mi!!MM!!Mn!!Mj!!Mm!!Mn#"N4#"L4#"K4&#GV"#GV&"HY!"HY"!IX$!IX"!ZX!!ZX&!DU%!DU&!BZ'!BZ
(!?d(!?d(!?d6!7v6!7v6!7v"!7v"!7v"!7v*!?e*"Ad*#Cc&!?e$"Ad"#Cc$!Fe%!Fe#!Gs%!Gs'>AM'>AM!!!!!!!!!!!!!!!!!!!!!!!!%':=0':=)+=8*,;7(';;-';;
/!8D(!8D/!3@-!3@.!4=-!4=!!!!G@-.@9;<91JK2)YZ+!chF$--E"12?"=:;!EG6)OP!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!j`!!mb!!zt!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!OO0!ZQ"!VG$!GV!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$%E;+,94(.?5$"FB!!!!!!!!"!@v-!@v!!!!!!!!!!?y/!?y!!Gl'!Gl
!!?l/!?l!!@t.!@t!!!!!!!!"%-=@%-=&.Eq-;8l$.Eq*;8l&.Er-;8i$.Er*;8i&.Du.<6k%.Du+<6k1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>
.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>
1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0?.R0?1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>
.R0>!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mn!"Ms!!!!!!!!."26."26."26."26!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&!@r&!Aa%!Eu!!X`*&9=,&9=+%9>-%9>'"@W!"fh&@Dx&@Dx"@Jx&@Hx!@Jx"@Lx&@Dx!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!"!KV"!KV'!AG&!AG&"CE+,55!!!!9!5a!!!!!!5a6".-!!!!!!!!!!!!!!!!+$7B-$7B04FH94FH!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-)6S-)6S-)6S-)6S
-)6S-(6T-(6T-'6U,)6S,)6S,)6S,)6S,)6S,(6T,(6T,'6U*'9?,'9?$!FT*)99,)99.'4B4*+91*+9--66,-662,,62,,6*(>>,#;B*)=<)(?=)%??*&>>%&H=14-,!!FL
(!FL$!Jw!!Jw-!5?,!6?$!Fd$!Fd$!Fd$!Fd%!Fd%!Fd%!Fd%!Fd,!6T,!6T,!6T,!6T-!6T-!6T-!6T-!6T!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
("?H("?H&"B`&"B`&"B`&"B`&"B`&"B`&"B`&"B`'"B`'"B`'"B`'"B`'"B`'"B`'"B`'"B`!!QS!!QS!!!!"!cx!!cx/!<;%)D@$'EB$&A>*&A>.-55--55)!MT!!MT)!MT
!!MT)!MT!!MT)!MT!!MT%!Db&!Db%!Db&!Db%!Db&!Db%!Db&!Db"!SL&!SL'%BL'!BP'"BO'"BO&%BL&!BP&"BO&"BO!"Bs,"Bs!"Bs,"Bs"!@S-!@S#!CQ)!CQ)$<M*$<M
%.@B*.@B-$99-$95(!AA&"EE.(561)..1)..-$99-$95-,56;8@;65KF41UK-+^W,*aV((i_&(kd&%ne##sg!!wh!#yh"&xj!(zl)*g`%*cU%)dY%'e`&#dd%!ib"#hb"!kf
*#eb"#l`'%eZ%)gZ$&h`'#bb&!fd&#fb"%k`""KP%!OM'"VRGF..@:<?90KM2/Y^-8^W5"&&)"<.!!!!!!!!!!!!!!!!!!!!!!!!(!:Z-!:Z("6)3"/-/"0/!!!!+"86!!!!
!!!!!!!!,";-,"0.!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"BB""BB!!Oa!!Oa!!Oa!!Oa!!Oa!!Oa!!Oa
!!Oa!!Oa!!Oa%!Oa%!Oa%!Oa%!Oa%!Oa%!Oa%!Oa%!Oa%!Oa%!Oa!!Oa%!Oa-!4P.!4P"*Gi"!Gr&*Gi&!Gr+#9@+#9@+#9@+#9@-!6e)!5g1!5g&%CD&%CD1!-Z1!-Z1!-Z
1!-Z1!-Z1!-Z1!-Z-$6B,$6B!!IC!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!.12...12(!AL),=9&)B</.34%!GY!!Sl.23,$!BF!!MP,#7;+!:H-34)&'A=$$IB)-@5(!BO
&!CR21+,-+49-)8:$!GM#!IS3,+6)!<C!!FF11..*!:?%!GE+#=<#!IC"!JD/-14(!AR'!CR/$0B$#IF"!RM"!_q!!!!'!FM&!GU010,""HH""HH!!^h!!!!22+*,!7T'!Bl
&$CC#"II0./3+!8;+!7C20,/&!CO#!HQ*!:K%#Vj!!fw+.;3+-:4!!Vh!!bw!!dl!!!!21*,,-74,,76!!Wf!!pr#!MN"!TU33))!!`m!!!!10-.%'D?!"MH0//0+!8<+!7C
32)*$%GE#&HD"#^e!!!!#!FG$!FM1/./"!JM!"WR,)<;+/;2+-;5%#DD$!HS!!MW*-:3'!@I%!BK/-34#!OV"!VV"#HF""JH"!KI"!KJ,*7:+!;Q!!Ha!!V_!!!!"!IJ"!KI
"!JW!!Nf.&2?"!LN"!PU03.*&!CU&!DZ-"1d!!!!!!LJ!!MK),<80-04&!DT&!EY,.74*+;8('A>$!LN#!SS.*2<+';7*'<;+-95!!Jm#!IQ"!LX'*?;'(C>+/71!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!gs6!gs(">C$!IO'!?K!!GP$!JPO$DD+"FG!!!!!!!!!!!!(#BD"!Kf!!MD!!MD!!M^!!M^!!M^
!!M^!!M^!!M^!!M^!!M^!!M^!!M^!!!!+!7R-!7R-$5?-$5?*'9@,'9@%#EH%$EF!!!!!!!!!!!!!!!!!!Mn!!Mn!!Mn!!Mn!!!!!!!!!!!!!!!!!!Mn!!Mn!!Mn!!Mn!!!!
!!!!!!!!!!!!!!Mn!!Mn!!Mn!!Mn!!!!!!!!!!!!!!!!!!!!(/0D!!!!!!7O(*0D!!!!(/0D!!!!!!7O(*0D!!!!(/0F!!!!!!7_(*0K!!!!!!7T!!!!!!7_!!7X!!Nu<!az
%!Ql&!TM"!Ns!!Og!!Pt!!U{!!ON6!^`&!PP&!PK!!OO%!_P"!PS&!QL*!=f+!=f*!>s*!>s!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$!PM%!O^#!QR!!SU!!QR!!Oa!!SR
!!!!!!!!!!!!!!Sn"!KK"!KK!!!!!!!!!!!!22+~*!99'$99*)99.-99!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!++:9++:9++:9++:9++:9++:9++:9++:9++:9++:9++:9
++:9++:9++:9++:9++:9("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T("?T!!Ms!!Ms!!Ms!!Ms!!Ms!!!!!!!!!!!!!!ac.!ac%!FS!!!!!!!!"!Hp%!Hp"!E}
(!E}!!!!!!!!!!Yb!!!!!!!!!!Oc!!Oc)!MT!!MT)!MT!!MT)!MT!!MT)!MT!!MT%!Db&!Db%!Db&!Db%!Db&!Db%!Db&!Db!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!x{&!{_!!fZ!!!!!!!!!!!!!!!!!!z_!!aa!!Qn)!vT%!`V'!GH!!Mh!!Mz!!Ju'!GI!!Mi!!Mz!!Jz&!HI!!Mi!!Mz!$Lw!!GH!!Mh!!Mz$!Ju!!GI!!Mi!!Mz
$!Jz!!HI!!Mi!!Mz"$Lw!!MR%%Ia!"Ag!!MY%%Ia!"Eg!!MY"!Le!"Hg!!MR-"Ag!%Ia!!MY)"Eg!%Ia!!MY&"Hg!!Le"!JJ#!JT!!QL!!QL!!KN#!KN!!!!!!!!,!7n#!KM
,!7n!!KM!!!!%!TU!!!!"!TU%!Fx!!KO$!Fx#!KO.!1d"!GI0!1d&!GI#!AM+!AM!!?D/!?D!#HC"!LE%"?F+"?F#"FL&"FL!!MZ!!MZ+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO
!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W
!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo
!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU
$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W
,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr"!KK"!KK"!KK"!KK"!KK"!KK"!KK"!KK"!KK!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!)!A73';?!'BC'4A:)/90).@1)!1p1!=b64'.4!+86!+S'"@C)"@C'!GH!17*!!GG717*!!BA.4>),!BA"4?)"!J76&86!!8F'1D="!K7
5!9F!&76$1C=%!GG#!GG!!M:#!KT!!8B$,B>!!M:7!7B!!JT),B>!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM.!2@/!2@-!3@/!3@+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf
!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr,$7=*!>@+$8="!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr%!9E
3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr1!9E!!bq!!bq!!!!!!!!!!!!!!kp"!jp!!a_"!`_!!!!!!!!*);:*);:('@;("@H'"@H
,$7='!>@,$8=+!12!!F>!!FF!!JF!!FJ!!IF!!FI!,7<!!BM!!Mh!!Ma!!MX!!MO!!!!!!Mk!!M|!!!!+-CA++CC*+DC,*BD"!LF-!AK"!LG'!GE-!AC(!FD!!!!!!!!!!!!
!!!!3!12!!FD!!AC!!GE!!LG!!AK!!LG!*BD!+DC!+CC!-CA!!!!!!M|!!Mk!!!!!!MO!!MX!!Ma!!Mf,!BM7,7<(!FI%!IF(!FJ$!JF(!FF(!F>!!!!!!!!!!!!!!!!#!HR
#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR#!HR
#!HR#!HR#!HR#!HR#!HR#!HR#!HR*!;R*!;R*!;R*!;R'!E8!!!!!!>?!'18!+2=!)CE&:@4"&LH$"JL-$AJ@-.6&!HG!!!!'!E8$!<4!!>?!'18!+2=!)CE&:@4"&LH$"JL
-$AJ@-.6&!HG!!!!#!E8!!HG!-.6!$AJ!"JL!&LH):@4+)CE<+2=='180!>?/!<4!!!!#!E8!!HG!-.6!$AJ!"JL!&LH):@4+)CE<+2=='180!>?/!<4!!!!($::$$>>$!JC
+!CF(!B?!!AI!!BA!!EB!!9E$05>!-1;2C0++2C<**DD/*?D8/6>0!>G'!GC!!!!-$::-$>>!!JC!!GC!!>G!/6>!*?D!*DD!2C<-C0+=-1;605>5!9E)!EB,!BA-!AI%!B?
!!CF!!!!%)7:%%>>!%MI!%EI!(IF6F)(-4A:+-CA7+7CF7((@+.31!,(8"45"!IK!!=J!!J=!!FJ!*3=!!FM!!!!3(8:-$>J!$MJ(!FM;)3=)!EI%!I<1!=J$!IJ$"343!*'
!+.2!6((!*8D!,DB!3B;/E*)$'JG)$EJ!!!!+'9:+'9:-'8:-'8:!!!!!!!!)!CV#!CV"!WX"!WX!!K^#!K^+!;E+!;E%!Db&!Db%!Db&!Db%!Db&!Db%!Db&!Db)!MT!!MT
)!MT!!MT)!MT!!MT)!MT!!MT!!Mj!!Ak-!Ak-!5W!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!4>'(46.295,,@5('8+0/6)-+5''(-'.-)+-.'3('(20-.5--!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!^T!!dX!"VG!"rE!!l?!"^F!!OC!!OC"!SI!!TI-!b^!!b^"!XG$!XG!!Ka+!Ka%!AT)!AT'!EK#!EK!!ET+!ET!!!!"!ZW
!!ZW"!ZW!!ZW!!NM"!NM!!NM"!NM!!MM!!MM+!98!!CB!+89!,CB+698++CC6+89+!CB!!MM!!MM+!98!!CB!+89!,CB+698++CC6+89+!CB!!MM!!MM+!98!!CB!+89!,CB
+698++CC6+89+!CB!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)!;?+!;?9!2j7!6o:!.b8!2h$!2j"!6o'!.b%!2h#!DW$!CH(!CH(!DW#!HK$"HJ"$LI
'!AE!%LH$"FL(!DI#%HG$!HG%!AC#!JH$%HG#!CH%!FM##II!!JK$"HL9(5D##II#!HK#(HE'#F4$"JJ#9I5$!GK$!HK$"HL!#KI##EI9(5D#!HK#!HK$"JG#9I5#!HM##KI
&#FI!)5C##II$"JJ#!HM!)5C$#HI$"HK#'JE("@0#!IV#!IV#!Ib#!Ib&!BA'!BA%!CE&!CE&!A>(!@>&!CC&!CC%!CD%!CD/+03/&08/'07/'07/'07&!DI($FJ!!MK(!BB
(!8;-!Ay&!>M!!Me!!MK!!FD)!==!!!!!!MC!!MM!!FM!!!!!'F@!!!!!!!!!!!!!!!!)%<<2"-1+"2,)"?;*"87("CE("FB&"UN)"53$"9<1!=?.)7@*!9>+!:8#!CB/!26
3",1+"2,)!?<*"87("CE("EB)"RI("63$":=1"==.)7@*"9=+!:8#!CB/!263",1*"4,("@;*"87("CE("EB&!UO("76$";>1"==/)6?*"9=+":7#!CB/!263",1*"4,)"?;
*"87("CE("EB&"UN)"54$":=0"?>0)4?*"9<+!:8#!CA/!26!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-"71!!!!!!!!!!!!!!!!*!=9(!=9!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Mf!!Mf*!9W,!9W!!Lz"!Lz,"84,"52("=<!!!!!!!!!!!!!!!!!!Mp!!Ml!!!!!!!!!!!!!!!!!!Mq!!Ml3+*5)!80(#::
&!HT7!7E!!MF!!7I"!Ec#!D=!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MA(!@I!!M9'!E9)"BS,!BU4#:L!'MC!6MD!!MY!!AG!!=V##AO$!H:#!KG!!E?!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!ME!!EN!!?U!!FU!!FO!!>@!$L^-!Aa-!A_-(AG!$M>!!AN!!AS!!AS!!MX5!9S+!CG3!;T)!EL!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!%!?L!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!)!?T'!?T((?J((?J%!IX!!IX,$;=!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!##Ik##Ik##Ik##Ik'"BJ&"BJ'"BJ&"BJ,!9W*!9W,!9W*!9W&!Db%!Db&!Db%!Db&!Db%!Db!!QU!!QU!!QU!!QU!!QU!!QU!!!!!!!!!!!!!!!!
,&6=-&6=+!7F-!7F'&F="&F=!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-!5O-!5O-!5O-!5O-!5O-!5O!&l}!!!!!!!!!!!!!!!!!+lx!!!!!!!!!!!!!!!!
!!!!!!!!'">V)">V()?o()?o!!Te!!Te!!!!4":u!":u!!!!9#3R##3R4%5T&%5T7"5T#"5T'%@E(%@E(!Fn!!Fn"!Km"!Lo,&Az"&Az,&Az"&Az,&Az"&Az,&Az"&Az!!M}
!!!!!!Kd!!9I!!KU!!MM"!L9!!ML$!JU8!6F%!Ic!!!!!!M|!!!!!!Hc!!4D!!IS!!ML!!L:!!MN!!MW4!:K#!Kd!!!!"!KG"!JGn{=AuH=B!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!j{=AcH=BL!>K<=:<"TJI$VFE%VB@$VDC#RJM'TEG)VAA(UCF,Y>A,W;=)T=?,U;>&VA<*T=>-R7A,S8@%"FG
'"DD#!JD!!@L!!L@!!Dk!!MX!!Mb!!Ml!!Ma"!Ld(!FK!!MM!!MM"!JD!!FK!!Ld!!Ma!!Ml!!Mb!!MX*!Dk"!L@.!@L!!MM!!MM)!D>!!EL!!LE!!J`&!HZ!!MZ!!Ik!!MZ
(!Fj#!KE!!MM!%MI"!D>!!KE!!Fj!!MZ%!Ik!!MZ!!HZ$!J`"!LE)!EL!!MM!%MI+!?E!!GI!!AI%!F:!";J!)LE)!EV!.M@!!M^+!CK$!?D!!BJ!!MZ!.M@!!DW!(MF2!<J
#!F8,!BH&!HJ(!39$!>L!!<J!!ML!!DY$%JI!!MW$0J>!)MB7*7=4!39!*7=!)MB!0J>!!MW!%JI*!DY!!ML2!<J-!>L(&D:!!MJ!!MM!!JQ!!MS!!MX!!MY$!JM!!MM!!MM
!!MJ!!MM!!MM!!MM!!JM!!MM!!MM!!MM!$MJ!!MM!!MM!!MM$!JU!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!M{!!MJ!!MM!!MM!!MM!!MM!!MM!!JM!!MM
!!MM!!MM!!MM!!MM!$MJ!!MM!!MM!!MM!!MM!!MM$!JM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!M_!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM"%L<!!!!!!!!!!MO'!@F!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"FV%!EW%&FR%%FS%#DU$#EU%!CI%%DE%%DE%$CF%#DG%"DH
%"D_%!D`%%DY%%DY%$DZ%#D^&"B>&"B>&"B>%"A3%"A3%"A3%#D>%#D>%#D>!!!!!!!!!!!!!!!!%{Gb%fGw!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!QM&"GI("BG"!KI0'/6+%47)"C?#"C?-#66,#66."52,"52.$190$19;%/9%%/9+"9:+"9:&"CE&"CE-"58-"58-"58-"58*";>*";>*";>*";>*";>*";>."3<."3<
,"6=-"6=2#*5!!Mq!!Mq##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik,!9W*!9W,!9W*!9W,!9W*!9W,!9W*!9W,!9W*!9W,!9W*!9W'"BJ&"BJ'"BJ&"BJ
'"BJ&"BJ'"BJ&"BJ'"BJ&"BJ'"BJ&"BJ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!G8a!!!!!!!!!!!!!!!!!!!!!!!!6G8a!!!!!!!!!!!!!!!!!!!!2%.3."1H+"6M0"/>
%+>@,,>?)+7<0)4C+)4C)'8E''7C+02:!!!!!!!!!!!!!!!!#!Ku!!Ku!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,!BB'"ED%#ED$!G4!#MF/!?M!!MH
!!MM!&KH!!?L!&MH'8A6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!EE$"CD%!DE%"BD!!Sv!!Sv!!Sv!!Sv!!Sv!!Sv#!Il
#!Il#!Il#!Il#!Il#!Il!!Uo!!Uo!!Uo!!Uo!!Uo!!Uo"!Ko"!Ko"!Ko"!Ko"!Ko"!Ko!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&8Bx!!!!!!!!!!!!
!!!!!!!!>r;6/GY`)/eu$'mu$#pk$"re%"r`$!s^$"nY?07?'*FG&(IJ&!OP/#GN.(EH-/D@+.GA+,GF*5@F"5FF'"CX%8E?"(HT&;BA%.CM)(BT.,4N/+2P#'Ai$)Ch%)Ci
%&Bk%'Fi&(Cf',@a6k005_2=+E=X&1Am&,@r%(@e&#9W'$9E))75'"AV%$DE'"@J'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV%$DE%$DE%$DE%$DE%$DE%$DE%$DE%$DE'"@J
'"@J'"@J'"@J'"@J'"@J'"@J'"@J*!Dj!!Dj0$0?0#0@0"0A0!0B0&0=0%0>*$;C*#;D*";E*!;F*&;A*%;B(#?L(#?L*#<H*#<H*#<H*"<H*#<H*#<H*#<H*#<H*#<H*#<H
!"Zd%-F.0%/C'2>-/!4G*!D5/-:;+#2G!%D70:71,)=91!5G$'<=/.43-!75,!75."63,"63,!85,!85*!<W)!<W!!9l!!9l!!9l!!9l!!!!!!!!!!!!!!!!&!D2!!MF0!>L
!!LF!!MM#(KF!!=K!(KF)==1!!!!!!!!!!Sl!!Sl&"LU!"LU!!MP!!LM!!LM!!LM!!!!4":w!":w!!!!'!Gw!!Gw""MY$"MY'"CA%"CA("BC%"BC/!16'&BB)!>A'!FC*!;:
("0./'29/'29/'29/'29/'29.)3<*"<G:1JE!"yq!!!!!!!!4"Gl*"Gl$/GE$&GN$'GM$'GM$)GK$(GL$'GM$'GM$&GN$%GO$$GP$%GO$$GP!!Qo+!Qo&'A^'&A_'&A_'&A_
'$Aa()?Y!!!!!!!!$%Gp$%Gp!!!!!!!!""KQ!!Kd"!Ig%!Ig$!Kd#"KQ$"B?)"B?2"-.0"-.$!GE!!LI!!LK!!LK!!HK!!HH!#FE!"JL!!LP!!MM!!KM!#MK#'HG%#IK#%KI
!#MK!!MO(!FM*'DD$!JK#!KM!!MK#!KK#!KI!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JB!!LL!!IM!!LK!"DI!$KJ!#JK!#JK'-DA('FI"&LH!!MM(!FJ%!IH&!HL$!JN!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$!HF!!LL!!EK!!LM"(LF""LL$!JL"!LK!!MO!!Mc!!Ml%!HY"!HY!!Ml!!Mc!!!!
!!!!!!!!!!!!!!!!!!!!""e{""e{""e{""e{""e{""e{""e{"*Tx!!!!!!!!"%^}"%_}"$Z~!!!!)*Tx!!!!!!!!"%^}!%_}#$Z~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA)$=F)%=O)&>N)&=N)(=L)'?M)&=N)&>N)%>O)$=P)#>Q)$>P)#>Q(&?e(&?e(&?e(&?e(&?e(&?e(&?e(&?e!!!!"!Lx
!!Lx!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!23+}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"?I!!!!/"?I!"Mg!"<g
2"<g23+S!!!!!'9y5'9y!!!!!!!!!!!!!!!!!!!!!"e{!"e{!"e{!"e{!"e{!"e{!"e{"!Lx!!!!!!Lx!!!!++95&#E~!!!!!!!!!!!!!!!!"(7z6(7z%!E2!!MF2!<K!!MF
!!MM#)KE!!<K!)KE*?;/&!BO'!BO!!fi!!!!!!fi!!!!)(=a)$=e)%>d)%=d)'=b)&?c)%=d)%>d)$>e)#=f)">g)#>f)">g+&9Q+#9T+$9S+$9S+%9R+%9R+$9S+$9S+#9T
+$9S+"9U+"9U+"9U1/,.1,-11.,/1-,01-,01-,01-,01,-11--01,-11-,01-,0!!!!10--+#7=+$9A3#,09!Z`"!Z`6!^}"!^}6e$*0#.l.(4g1#2l/&3i6e$*0#.l.(4g
1#2l/&3i6e$*0#.l.(4g1#2l/&3i'&9>-':=4(68(162,!)3.'<B%'==2(95-/.6*!@<:*-6*.<5)!493513(&78,7-,0"75&'86:5)+7&/04.18&&:<./.4'%<:3+48,,:7
('45/%=='$:A1152.)=7,*371.54!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!059?&59?-+?J#+?J-+?J#+?J-+?J#+?J
-+AF!+AF.+>A#+>A,+>F%+>F0(>l!(>l"!Jn"!Jn'"Cg'"Cg+!9B+!9B+!9B+!9B+":H+":H*":H*":H'#GU!#GU'#GU!#GU#"KU!"KU""Wf*"Wf""Wf*"Wf""Wh*"Wh,.65
-+650+06-.540,098"eF!"eF3#22*#22D!TT!!TTU$TT,$TTJ#23?#23J#23?#23$!BB(!BB-!=B%!=B/!1C/!1C/!1C,/75*.950#48+#48T$UU,$UU0,08.,33,"AA""AA
0#9<&#9<I"DA."DA/"44+"44*090).;1'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV'"AV%$DE%$DE%$DE%$DE%$DE%$DE%$DE%$DE%$DE
%$DE%$DE%$DE%$DE%$DE%$DE%$DE'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J'"@J$#GU$#GU$#GU$#GU$#GU$#GU$#GU$#GU$#GU$#GU
$#GU$#GU$#GU$#GU$#GU$#GU$#GU!!LJ%!EI,*85.+60+*93)*=5'"AD+*:1!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MC
]], "[\r\n]+", "")

-- Sorted 11-byte base-91 packed overflow dictionary for single-frame items exceeding 90px (BUG-130):
-- Record format: oid(3 chars) + x(2) + y(2) + w(2) + h(2)
EquipmentData.LegacyBBoxOverflowData = string.gsub([[
!!'!!!"!M"/!!(!!!"!:".!!)!4!"!:"-!!+!!!"!:".!!,!3!"!;",!!-!!!"!<"/!!.!2!"!<".!!/!!!"!:".!!0!4!"!:"-!!;!!!"!M"0!!<!/!"!?"0!!=!!!"!>"0
!!>!0!"!/"!!!?!!!"!>"0!!@!1!"!="/!!A!/!"!?"/!!B!!!"!>"/!!C!!!"!?"0!!D!1!"!="/!!I!!!"!M"/!!J!!!"!<"/!!K!2!"!<".!!T!!!"!M"0!!U!!!"!<"0
!!V!3!"!;"/!!X!!!"!<"0!!Y!3!"!;"/!!Z!!!"!<"0!!^!3!"!;"/!!_!!!"!<"0!!`!3!"!;"/!!i!!!"!M"/!!j!2!"!<".!!l!!!"!<"/!!n!!!"!<"0!!o!3!"!;"0
!!p!3!"!;"0!!q!!!"!<"0!!{!.!"!@"4!!|!!!"!@"5!!}!!!"!M"6!!~!.!"!3"'!"!!.!"!@"4!""!!!"!@"5!"#!.!"!@"4!"$!!!"!@"5!"3!!!"!M"5!"4!.!"!@"4
!"6!!!"!@"5!"8!!!"!M"'!"9!!!"!M"'!":!!!"!M"'!"D!!!!!M"J!"E!!!!!M"J!"F!!!"!M"I!"G!!!"!M"I!"H!!!"!M"I!"I!!!!!M"I!"J!!!"!M"I!"K!!!!!M"J
!"P!!!!!M"J!"Q!!!!!M"J!"R!!!"!M"J!"S!!!!!M"I!"T!!!"!M"J!"U!!!!!M"J!"V!!!"!M"3!"W!,!"!B"6!"X!!!"!A"6!"Y!,!"!6"+!"Z!-!"!@"5!"^!"!"!@"6
!"_!,!"!B"3!"`!!!"!A"2!"a!!!"!A"6!"b!-!"!A"6!"o!!!"!M".!"p!4!"!:"-!"q!!!"!9".!"s!4!"!:",!"t!!!"!9",!"u!2!"!<"/!"v!!!"!<".!"w!!!"!M"0
!"x!!!"!9".!"y!5!"!9".!"{!!!"!9",!"|!4!"!:",!"}!2!"!<"/!"~!!!"!<".!#$!4!"!:"-!#%!!!"!9".!#&!4!"!:".!#'!!!"!9".!#0!!!!!M">!#1!!!"!M"6
!#2!!!"!M"3!#3!!!"!A"2!#4!-!"!A"6!#5!!!"!A"4!#6!-!"!A"5!#7!-!"!5"&!#8!!!"!M"4!#9!-!"!A"6!#:!!!"!A"4!#=!!!"!5"&!#>!9!"!5"&!#?!!!"!M"6
!#B!-!"!A"6!#C!!!"!A"6!#O!!!"!5"&!#P!9!"!5"&!#S!!!"!A"2!#T!-!"!A"6!#U!!!"!A"2!#V!)!"!A"6!#W!!!"!A"2!#X!@!"!A"3!#Y!!!"!A"2!#Z!5!"!A"6
!#^!-!"!A"6!#_!7!"!A"2!#`!-!"!A"6!#a!!!"!A"2!#b!-!"!A"6!#c!"!"!A"2!#d!-!"!A"6!#e!(!"!A"2!#f!!!"!M"0!#g!!!"!;"0!#h!3!"!;"0!#j!!!"!;"0
!#k!3!"!;"0!#l!!!"!M"0!#m!!!"!;"0!#n!3!"!;"0!#p!!!"!;"0!#q!3!"!;"0!#r!!!"!M"0!#s!!!"!;"0!#t!3!"!;"0!#v!!!"!;"0!#w!3!"!;"0!$"!!!"!M"/
!$#!!!"!;"/!$%!3!"!;"/!$+!*!"!;"/!$,!3!"!;"/!$-!!!"!;"/!$.!*!"!;"/!$/!3!"!;"/!$0!!!"!;"/!$1!3!"!;"0!$3!!!"!;"0!$7!!!"!M"/!$8!!!"!<"/
!$9!2!"!<"/!$;!!!"!M"/!$<!!!"!<"/!$=!2!"!<"/!$>!!!"!<"/!$?!2!"!<"/!$@!!!"!<"/!$A!2!"!<"/!$B!!!"!M"/!$C!!!"!<"/!$D!2!"!<"/!$E!!!"!M"/
!$F!!!"!<"/!$G!2!"!<"/!$H!!!"!<"/!$I!2!"!<"/!$J!!!"!<"/!$K!2!"!<"/!$L!!!"!L"/!$M!2!"!<"/!$O!!!"!<"/!$U!!!"!6"+!$V!8!"!6"+!$Y!!!"!M"/
!$_!!!"!M"/!$`!!!"!<"/!$a!2!"!<"/!$b!!!"!M"0!$c!!!"!<"/!$d!2!"!<"/!$e!!!"!<"/!$f!2!"!<"/!$g!!!"!<"/!$h!2!"!<"/!$i!!!"!<"/!$j!2!"!<"/
!$k!!!!!M"6!$l!!!!!A"6!$m!-!!!A"6!$n!-!"!5"*!$o!!!!!A"6!$p!-!!!A"6!$q!!!!!M"6!$r!-!!!A"6!$s!!!!!A"6!$t!-!"!5"*!$u!-!!!A"6!$v!!!!!A"6
!%!!!!!!M"6!%"!!!!!A"6!%#!-!!!A"6!%(!!!"!L"'!%*!!!!!M"?!%+!$!!!J"?!%,!!!!!J"?!%-!"!"!K":!%.!!!"!M"<!%/!!!!!M"?!%0!!!"!M"<!%1!!!"!M")
!%2!!!"!M"'!%?!-!!!A""!%@!-!!!A"6!%A!!!!!B"!!%B!!!!!A"6!%C!!!!!A"!!%D!-!!!A""!%E!-!!!A"6!%F!-!!!A""!%G!!!!!A"6!%H!!!!!A"!!%I!)!"!="*
!%J!1!"!="*!%K!!!"!="*!%Y!"!"!L"'!%Z!!!"!M"+!%^!!!"!;"-!%_!!!"!<"+!%a!3!"!;"-!%b!2!"!<"+!%c!!!!!="0!%d!1!!!="0!%e!!!"!V"-!%f!<!"!O"-
!%g!N!"!V"-!%h!:!"!O"-!%n!!!"!M"+!%o!2!"!<"+!%p!!!"!<"+!%r!2!"!<"+!%s!!!"!<"+!%t!!!"!:"'!%u!4!"!:"'!%v!!!"!<"'!%w!3!"!;"'!%x!!!"!<"+
!%y!2!"!<"+!%z!!!"!<"'!%{!3!"!;"'!%|!!!"!:"'!%}!4!"!:"'!%~!!!"!<"'!&!!3!"!;"'!&)!!!"!M"3!&*!!!"!A"3!&+!-!"!A"5!&,!-!"!5"&!&-!!!"!A"4
!&.!-!"!A"5!&/!!!"!M"4!&1!!!"!A"2!&3!-!"!A"5!&5!!!"!M"5!&7!!!"!A"5!&9!-!"!A"5!&@!9!"!5"%!&A!!!"!5"$!&J!!!!!M"=!&K!!!!!M">!&L!!!!!M">
!&N!!!"!M"'!&O!!!"!M"'!&P!#!"!7"'!&Q!5!"!7"'!&Y!!!"!M"/!&Z!!!"!<"0!&^!2!"!<"/!&`!!!"!<"/!&a!2!"!<"/!&b!!!"!<"/!&c!2!"!<"/!&d!!!"!<"/
!&e!2!"!<"/!&f!!!"!<"/!&g!2!"!<"/!&l!!!"!C"$!&n!(!"!="1!&o!!!"!C"#!&p!+!"!/"5!&q!+!"!C"$!&r!5!"!0":!&s!*!"!="1!&t!+!"!C"#!&u!5!"!/"5
!&v!*!"!0":!&w!5!"!%"B!&~!6!"!8".!'!!!!"!8"1!'"!!!"!M"2!'%!!!"!M"*!'&!6!"!8"*!''!!!"!8"*!'+!!!!!:",!',!!!"!8"*!'-!6!"!8"*!'.!4!!!:",
!'/!!!!!M"=!'0!!!!!M">!'1!!!!!M">!'3!!!"!M"'!'4!!!"!M"'!'5!#!"!7"'!'6!5!"!7"'!'@!!!"!>";!'A!0!"!>";!'B!!!"!M";!'C!0!"!/"+!'H!!!"!>":
!'I!0!"!>":!'K!!!!!M"6!'L!!!!!A"6!'M!-!!!A"6!'N!!!!!M"6!'O!!!!!A"6!'P!-!!!A"6!'Q!!!!!M"6!'R!!!!!A"6!'S!-!!!A"6!'T!!!!!M"6!'U!!!!!A"6
!'V!-!!!A"6!'W!-!"!5"*!'X!-!"!5"*!'Y!-!"!5"*!'Z!-!"!5"*!'^!!!!!O"L!'_!!!!!O"L!'`!!!!!O"L!'a!!!!!O"L!'b!!!!!O"L!'c!"!!!P"L!'d!!!"!O"K
!'e!!!!!O"L!'f!!!!!O"L!'g!!!!!O"L!'h!!!!!O"L!'i!!!!!O"L!'j!!!"!O"K!'k!#!!!O"L!'l!!!!!O"L!(%!!!"!@"2!(&!.!"!@"2!(5!!!"!M"0!(6!!!"!;"0
!(7!3!"!;"0!(9!!!"!;"0!(:!3!"!;"0!(;!!!"!M"0!(<!!!"!;"0!(=!3!"!;"0!(?!!!"!;"0!(@!3!"!;"0!(A!!!"!M"0!(B!!!"!;"0!(C!3!"!;"0!(K!*!"!;"/
!(L!3!"!;"/!(M!!!"!;"/!(N!*!"!;"/!(O!3!"!;"/!(P!!!"!;"/!(Q!3!"!;"0!(R!!!"!;"0!(T!!!"!M"/!(U!!!"!;"/!(W!3!"!;"/!(d!3!"!;"0!(f!!!"!;"0
!(n!!!"!M"5!(o!!!"!M"5!(p!!!!!M"J!(q!!!!!M"J!(r!!!"!M"5!(s!!!!!M"J!(t!!!"!M"5!)'!!!!!M"=!)(!!!!!M">!))!!!!!M">!)+!!!"!M"'!),!!!"!M"'
!)-!#!"!7"'!).!5!"!7"'!)1!!!!!M"=!)2!!!!!M">!)3!!!!!M">!)4!!!"!M"'!)5!!!"!M"'!)`!!!"!>"9!)a!0!"!>":!)b!!!"!>"9!)c!'!"!>"9!)d!!!"!>":
!)e!7!"!>":!)f!"!"!>":!)g!.!"!>":!)h!0!"!>";!)i!9!"!>";!)j!0!"!>";!)k!!!"!>";!)l!0!"!>";!)m!"!"!>":!)n!0!"!>";!)o!'!"!>"9!)p!!!"!A"2
!)q!-!"!A"6!)r!!!"!A"2!)s!*!"!A"5!)t!!!"!A"2!)u!@!"!A"5!)v!!!"!A"2!)w!3!"!A"6!)x!-!"!A"6!)y!9!"!A"2!)z!-!"!A"6!){!!!"!A"2!)|!-!"!A"6
!)}!!!"!A"4!)~!-!"!A"6!*!!(!"!A"2!*"!!!"!;".!*#!3!"!;"0!*$!!!"!;".!*%!!!"!;")!*&!!!"!;".!*'!;!"!;"-!*(!!!"!;".!*)!!!"!;")!**!5!"!;"-
!*+!:!"!;",!*,!5!"!;"-!*-!!!"!;".!*.!5!"!;"-!*/!!!"!:"-!*0!5!"!;"-!*1!!!"!;"/!*2!!!"!9".!*3!3!"!:"-!*4!!!"!9".!*5!%!"!:"-!*6!!!"!9".
!*7!;!"!:"-!*8!!!"!9".!*9!#!"!:"-!*:!4!"!:"-!*;!8!"!9".!*<!4!"!:"-!*=!!!"!9".!*>!4!"!:"-!*?!!!"!9".!*@!4!"!:"-!*A!"!"!9".!*B!!!"!C">
!*C!,!"!B">!*D!!!"!C">!*E!(!"!B">!*F!#!"!C"=!*G!>!"!B">!*H!#!"!C"=!*I!C!!!B"=!*J!,!"!B">!*K!7!"!C">!*L!,!"!B">!*M!!!"!C">!*N!.!"!B"<
!*O!$!"!B">!*P!.!"!B"<!*Q!'!"!C">!*V!!!!!M"=!*W!!!!!M">!*X!!!!!M">!*Z!!!"!M"'!*^!!!"!M"'!*_!#!"!7"'!*`!5!"!7"'!*p!!!"!M"/!*q!!!"!<"/
!*r!2!"!<"/!*t!!!"!M"/!*u!!!"!<"/!*v!2!"!<"/!*w!!!"!<"/!*x!2!"!<"/!*y!!!"!<"/!*z!2!"!<"/!*{!!!"!M"/!*|!!!"!<"/!*}!2!"!<"/!*~!!!"!M"/
!+!!!!"!<"/!+"!2!"!<"/!+#!!!"!<"/!+$!2!"!<"/!+%!!!"!M"/!+&!!!"!<"/!+'!2!"!<"/!+(!!!"!<"/!+)!2!"!<"/!+*!!!"!L"/!++!2!"!<"/!+-!!!"!<"/
!+3!!!"!M"/!+Z!!!"!M"1!+^!!!"!>"0!+_!0!"!>"0!+`!0!"!/"!!+a!!!"!M"0!+b!!!"!>"0!+c!0!"!>"0!+d!0!"!/"!!+i!!!"!M"1!+j!!!"!>"0!+k!0!"!>"0
!+l!0!"!/"!!+m!!!"!>"0!+n!0!"!>"0!+o!!!"!M"0!+p!!!"!>"0!+q!0!"!>"0!+r!0!"!/"!!+s!!!"!M"1!+t!!!"!>"0!+u!0!"!>"0!+v!!!"!M"1!+w!!!"!>"0
!+x!0!"!>"0!,Y!3!"!;"2!,Z!!!"!=".!,k!!!"!9"2!,l!!!"!9"2!,m!6!!!8"$!,p!!!!!:"$!,s!!!"!M"/!,t!!!"!;"/!,v!3!"!;"/!,x!!!"!M"/!,y!!!"!;"/
!,{!3!"!;"/!-#!!!"!M"/!-$!!!"!;"/!-&!3!"!;"/!-(!!!"!M"/!-)!!!"!;"/!-+!3!"!;"/!-:!!!"!M"p!-;!6!!!7"H!-<!!!!!M"o!-=!!!"!7"G!->!!!"!M"q
!-?!7!"!/"J!-@!7!"!/"J!-A!7!"!/"J!-B!7!!!2"^!-C!7!"!("$!-G!0!"!("$!-H!&!!!2"Z!-I!)!!!/"K!-J!)!!!/"K!-K!)!"!/"J!-L!!!"!M"q!-R!!!"!M"p
!-S!!!"!M"p!-T!!!"!M"p!-U!!!"!M"p!-V!!!"!M"p!-W!!!"!M"p!-X!!!!!M"o!-Y!!!!!M"o!-Z!!!!!M"o!-^!!!!!M"o!-_!!!!!M"o!-`!!!!!M"o!-b!!!"!7"G
!-c!!!"!7"G!-d!!!"!7"G!-e!!!"!7"G!-f!!!"!7"G!-g!!!"!L"G!-i!6!!!7"H!-j!6!!!7"H!-k!6!!!7"H!-l!6!!!7"H!-m!6!!!7"H!-n!6!!!7"H!1E!!!!!M""
!1J!A!!!`"'!1P!#!!!`"(!30!!!"!<"/!31!2!"!<"/!32!!!"!="/!33!!!"!<")!34!!!!!<"/!35!8!"!<"/!36!!!"!="/!37!!!"!=",!38!3!"!="/!39!:!"!<")
!3:!2!"!<"/!3;!!!"!<"/!3<!3!"!="/!3=!!!"!<".!3>!2!"!<"/!3?!$!"!=",!3@!!!"!:"5!3A!4!"!:"5!3B!!!"!:"5!3C!$!"!:"3!3D!!!"!9"5!3E!:!"!:"5
!3F!!!"!9"5!3G!!!"!:"4!3H!4!"!:"5!3I!:!!!:"5!3J!4!"!:"5!3K!!!"!:"5!3L!4!"!:"5!3M!!!"!:"5!3N!4!"!:"5!3O!'!"!:"5!3P!!!"!9"-!3Q!7!"!9"-
!3R!!!"!9"-!3S!&!"!9".!3T!!!"!9",!3U!?!"!9".!3V!!!"!9"-!3W!"!"!9"-!3X!5!"!9"-!3Y!;!"!9"-!3Z!5!"!9"-!3^!!!"!9"-!3_!5!"!9"-!3`!!!"!9"-
!3a!5!"!9"-!3b!#!"!9"-!3c!!!!!;"-!3d!4!"!:")!3e!!!"!;"-!3f!"!"!:"*!3g!!!"!;"*!3h!?!"!;"+!3i!!!"!;"-!3j!$!"!;"+!3k!3!"!;"-!3l!;!"!;"*
!3m!4!"!:"-!3n!!!"!:"*!3o!3!"!;"-!3p!!!"!;"-!3q!4!"!:"-!3r!!!"!;"-!3s!!!"!:"3!3t!4!"!:"5!3u!!!"!;"4!3v!#!"!:"2!3w!!!"!:"3!3x!?!"!;"2
!3y!!!"!;"4!3z!#!"!;"2!3{!3!"!;"4!3|!;!"!:"3!3}!4!"!:"3!3~!!!"!:"6!4!!3!"!;"4!4"!!!"!;"6!4#!4!"!:"3!4$!#!"!;"/!4%!!!"!<"7!4&!2!"!<"7
!4'!!!"!="7!4(!!!"!<"1!4)!!!"!<"7!4*!8!"!="6!4+!!!"!="6!4,!!!"!="6!4-!3!"!="6!4.!:!"!<"4!4/!2!"!<"7!40!!!"!<"7!41!3!"!="7!42!!!"!<"8
!43!2!"!<"7!44!"!"!="2!45!!!"!;"/!46!3!"!;"/!47!!!"!;"/!48!"!"!;")!49!!!"!;"/!4:!=!"!;",!4;!!!"!;"/!4<!"!"!;".!4=!3!"!;"/!4>!;!"!;"/
!4?!3!"!;"/!4@!!!"!;"/!4A!3!"!;"/!4B!!!"!;"/!4C!3!"!;"/!4D!!!"!;"/!4E!!!"!<"-!4F!2!"!<"-!4G!!!"!<"-!4H!!!"!<")!4I!!!"!<"-!4J!>!"!<"*
!4K!!!"!<"-!4L!"!"!<")!4M!2!"!<"-!4N!:!"!<"*!4O!2!"!<"-!4P!!!"!<"-!4Q!2!"!<"-!4R!!!"!;"-!4S!2!"!<"-!4T!#!"!<"(!4U!!!"!9",!4V!5!"!9",
!6G!!!"!d"E!6I!"!"!L"H!6Z!!!"!L"H!6_!!!"!d"E!6f!!!!!M":!72!"!!!:"9!73!4!"!:"9!7N!3!!!:"9!7O!!!"!:"9!7s!>!"!>"+!7t!)!"!S"+!7u!)!"!>"+
!7v!!!"!>"+!7w!6!"!>"+!7x!!!"!>"+!7y!!!"!>"+!7z!!!"!>"+!7{!:!"!>"+!7|!!!"!>"+!7}!!!"!>"*!7~!6!"!>"+!8!!6!"!>"+!8"!6!"!>"+!8#!!!"!="+
!8$!6!"!>"+!8%!!!"!>"*!8&!6!"!>"+!8'!#!"!>"+!96!2!"!T"&!97!-!"!T"&!9:!/!"!O"#!9=!5!"!O"#!9>!!!"!L"I!9?!"!"!L"I!9k!!!"!M"p!9l!7!"!7"F
!9n!!!"!N"7!9o!!!"!7"F!9p!!!"!M"n!9q!!!"!N"7!9s!1!"!>"#!9t!!!!!N"9!9v!!!"!M"p!9w!7!"!6"F!9y!!!!!N"9!9z!!!"!M"p!9{!"!"!6"F!9|!"!!!L"!
!9~!!!"!c"I!:&!*!"!T"G!:K!"!!!e"I!:L!#!!!c"I!:M!"!!!c"I!:N!!!!!f"I!:Y!=!%"$!f!:^!9!"""!k!:b!<!%"$!f!:c!=!%"$!f!:d!3!#!~",!:e!3!"!~",
!:f!-!""1")!:g!3!"!z"#!:i!;!""!!}!:j!1!""3"#!:k!2!""2""!:l!!!!!M"r!:m!7!!!/"K!:n!7!!!/"K!:o!7!!!/"K!:q!!!!!M"r!:r!)!!!/"K!:s!)!!!/"K
!:t!)!!!/"K!:v!!!"!M"p!:w!7!"!7"F!:x!!!"!M"p!:y!!!"!M"p!:z!!!"!M"p!:{!!!"!M"p!:|!!!"!M"p!:}!!!"!M"p!:~!7!"!7"F!;!!7!"!7"F!;"!7!"!7"F
!;#!7!"!7"F!;$!7!"!7"F!;%!7!"!7"F!;&!!!"!M"n!;'!!!"!7"F!;(!!!"!M"n!;)!!!"!M"n!;*!!!"!M"n!;+!!!"!M"n!;,!!!"!M"n!;-!!!"!M"n!;.!!!"!7"F
!;/!!!"!7"F!;0!!!"!7"F!;1!!!"!7"F!;2!!!"!7"F!;3!!!"!7"F!;4!!!"!M"p!;5!7!"!6"F!;6!!!"!M"p!;7!!!"!M"p!;8!!!"!M"p!;9!!!"!M"p!;:!!!"!M"p
!;;!!!"!M"p!;<!7!"!6"F!;=!7!"!6"F!;>!7!"!6"F!;?!7!"!6"F!;@!7!"!6"F!;A!7!"!6"F!;B!!!!!M"o!;C!"!"!6"F!;D!!!!!M"o!;E!!!!!M"o!;F!!!!!M"o
!;G!!!!!M"o!;H!!!!!M"o!;I!!!!!M"o!;J!"!"!6"F!;K!"!"!6"F!;L!"!"!6"F!;M!"!"!6"F!;N!"!"!6"F!;O!"!"!6"F!=L!&!"!B"2!=M!'!"!B"2!>E!#!!!K"'
!>I!!!!!K"'!>M!!!!!M"+!>O!!!!!M"+!>R!!!!!M"+!>U!!!!!M"+!>W!!!!!M"+!>^!#!"!K"*!>d!!!!!M"+!>f!!!!!M"+!@<!"!!!4"*!@=!"!!!4"*!@>!#!"!4"%
!@?!#!"!4"%!@@!#!"!8"+!@A!#!"!8"+!AR!"!"!H".!AT!%!"!H".!C2!!!"!N"`!C5!!!"!N"`!C7!#!!!I",!DE!#!""<#G!DF!&!!"F#"!DH!#!"",!M!DN!*!!"&"A
!DX!2!""G"6!DZ!A!"","x!D}!/!""""4!D~!&!!"0";!E!!6!!!y":!E"!%!""8"r!E#!"!!"?"P!E$!"!!"?"P!E%!8!"!y"m!E&!3!!"+"@!E'!3!!"+"@!E(!(!!"8"r
!E)!"!""B"S!E*!"!""B"S!E+!,!"!}"p!E,!(!""""d!E-!;!"!n"r!E.!8!!!t"k!E/!1!""("`!E0!%!"">"R!E1!%!"">"R!E2!,!!"X">!E3!$!!"m"<!E4!$!!"m"<
!E5!2!!!}"d!E6!"!""H"=!E7!"!""H"=!E8!)!!";"b!E9!!!!"L"D!E:!!!!"L"D!E;!1!""2"V!E<!!!!"M"K!E=!!!!"M"K!E@!4!"!:"*!EB!-!"!A"%!ED!!!"!:"*
!EF!!!"!A"#!EM!(!!"2"~!EN!!!!">"B!EO!!!!">"B!EP!#!""6"{!EQ!#!!"9"G!ER!#!!"9"G!ES!(!!"/"w!ET!!!"">"I!EU!!!"">"I!EV!*!""0"o!EW!%!!"5"N
!EX!%!!"5"N!F*!!!!!R"(!F+!%!"!>"4!F.!$!""D!f!F/!3!""0"S!F0!2!""0!J!F1!"!!!G"B!F2!!!!!G"B!F;!%!"!J"A!F<!!!"!M%>!F=!!!"!M%D!F>!!!"!J%6
!F?!:!"!5"1!F@!!!"!N"o!FA!!!"!N#$!FB!!!"!N#=!FC!!!"!N#>!FD!!!"!N#*!FE!!!"!N"i!FG!!!"!M"c!FH!!!"!M#,!FI!!!!!M#K!FJ!!!"!N#I!FK!!!"!N#8
!FL!!!"!N"c!FM!!!"!."(!FO!!!"!N"/!FP!!!"!N#D!FR!!!"!M${!FS!!!"!M%/!FT!!!"!M$V!FU!!!"!I"(!FV!-!"!A"'!FW!!!"!M"W!FX!!!"!M"{!FY!!!"!M#*
!FZ!!!"!M#1!F^!!!"!M"{!F_!!!"!M"I!F`!?!"!/"D!Fa!!!"!M#$!Fb!!!"!M#<!Fc!!!"!M#S!Fd!!!"!M#V!Fe!!!"!M"}!Ff!!!"!G"A!Fh!!!"!N";!Fi!!!!!N#T
!Fj!=!"!3"%!Fl!!!"!M#u!Fm!!!"!U$>!Fn!!!"!M$@!Fq!!!"!M"S!Fr!!!"!M"k!Fs!!!!!M"r!Ft!!!"!M"Z!Fu!!!"!M";!Fx!!!"!N"W!Fy!!!"!N#,!Fz!!!"!N#2
!F{!!!"!N"z!F|!!!"!F"O!F~!!!"!N#9!G#!&!"!I$#!G$!!!"!M$#!G%!!!"!M#_!G&!2!"!<"+!G'!!!"!M"X!G(!!!!!M"d!G)!!!"!M"X!G*!!!"!C"4!G+!*!"!D"3
!G,!!!"!M"M!G-!!!"!M"X!G.!!!"!M"S!G/!!!"!M"=!G1!!!"!N"n!G3!1!"!w"I!G4!!!""2"8!G5!!!""2"8!G6!!!""2"8!G7!'!""="Q!G8!!!""J"G!G9!!!""J"G
!G:!!!""J"H!G;!8!""+"h!G<!-!""="W!G=!-!""="W!G>!-!""="W!G?!F!"!l"V!G@!>!"""":!GA!>!"""":!GB!>!"""":!GC!*!"!r"I!GD!(!"!u",!GE!(!"!u",
!GF!(!"!u",!GG!,!"!b"=!GH!'!"!m"/!GI!'!"!m"/!GJ!'!"!m"/!GR!!!!!M"+!GT!!!!!M"+!GV!!!!"M"K!GW!!!"!M"$!GX!!!!!M"'!IX!!!"!M""!I^!!!"!M""
!Iw!!!"!M""!Ix!!!"!M""!I{!!!"!M""!I|!!!"!M""!J.!.!"!?"(!L=!!!!!F",!L>!!!!!F",!L?!(!!!F"+!L@!(!!!F"+!LA!$!!!D",!LB!$!!!D",!MV!.!"!@""
!MY!!!"!@""!MZ!/!"!?""!M`!!!"!?""!O&!!!"!T"'!O'!&!"!J")!O(!,!"!E"'!O)!&!"!S"'!O*!!!"!T"'!O+!&!"!J"(!O,!,!"!N"A!O-!&!"!S"'!O;!1!"!J"!
!O<!1!"!H"!!O=!1!"!J"!!O>!1!"!T"!!P$!!!"!H">!P%!!!"!N#j!P&!!!"!N#e!P'!!!"!N#6!P(!C!"!,"6!P)!'!"!H">!P*!!!"!N#j!P+!!!"!N#e!P,!!!"!N#6
!P-!!!"!,"6!P6!5!"!9"j!P7!!!"!M#"!P8!!!"!M"t!P9!!!"!9"^!P:!!!"!9"j!P;!!!"!M#"!P<!!!"!M"t!P=!5!"!9"^!QU!w!"!J"(!Q_"!!"!#!c!Q`"!!"!$!f
!Qc!T!"!L"+!R<!!!!!M#c!R=!!!!!M#V!R>!!!!!M#O!R?!!!!!H"G!S,!4!"!O"#!S0!9!"!O"#!SG!!!"!M">!SH!7!"!6")!SJ!!!"!M"6!T0!!!!!K"6!T2!!!!!E"!
!T7!!!"!A"2!T8!!!"!A"2!T9!!!"!A"2!T:!-!"!A"5!T;!-!"!A"5!T<!,!"!B"5!TC!-!"!A""!TD!!!"!A""!TE!!!!!K"6!TF!!!!!K"6!TG!!!!!L"6!Ta!&!!!K"6
!Tc!&!!!K"6!Th!7!"!8"!!Ti!!!"!N"$!Tk!&!!!K"6!Tl!%!!!L"6!U+!%!"!I"#!U7!!!"!I"#!UD!!!!!N"c!UF!(!"!0"(!UG!!!!!N"N!UH!!!!!K"9!UI!!!"!R"8
!US!!!!!N"4!UT!!!"!E"$!UU!)!"!F"+!UV!&!!!I":!UW!!!!!D">!UZ!!!"!N#7!U^!!!"!N#7!U_!!!"!N#x!U`!!!"!N%'!Ua!!!!!N%3!Ub!!!"!N$x!Uc!!!!!N$h
!Ud!!!"!N$)!Ue!!!!!A"S!Uf!>!"!1"^!Ug!!!!!N#v!Uh!!!!!N$Z!Ui!!!!!N$f!Uj!!!!!N$h!Uk!!!!!N$j!Ul!!!!!N$A!Um!!!!!N$(!Un!!!"!N#W!Uo!!!"!N#1
!Up!+!!!D">!Uq!!!!!I":!Uu!!!!!I"!!Uz!7!"!8"%!U{!!!"!N"'!U~!!!"!N"8!V!!!!"!N"(!V"!(!!!B#'!V#!%!!!B#'!V$!!!#!D"8!V%!!!"!F";!V&!!!"!C"<
!V'!!!"!C"=!V(!8!"!E"8!V)!:!"!C"8!V*!B!"!;"0!V+!Q!"!,"&!V/!8!,!7"4!V0!*!"!F"8!V1!*!"!;"0!V2!*!"!,"&!V3!*!"!C"8!V4!*!"!F"8!V5!*!"!;"0
!V6!*!"!,"&!X2!!!!!N"c!X4!8!"!0"(!X5!!!!!N"d!X6!$!!!K"9!X7!#!"!R"8!Z7!9!"!6"6!Z`!"!""K"E!Zu!3!!!<"8!Zv!!!"!N"?!Zw!!!"!N".!^g!!!"!M"-
!^h!!!"!M".!_1!!!!!R"'!_;!>!"!R""!_C!!!"!R""!_E!>!!!R"'!_H!!!"!M"-!_M!!!"!M".!_y!;!"!C"9!_z!D!"!@":!_|!!!"!M"-!`"!!!"!M".!`$!D!"!:";
!`j!4!!!:"9!`k!4!!!:"9!`~!+!!!C"#!a!!!!!!C"#!a"!+!!!C"#!a#!!!!!C"#!a$!+!!!C"#!a%!!!!!C"#!a&!+!!!C"#!a'!!!!!C"#!a@!.!!!@"$!aA!!!!!@"$
!aB!.!!!@"$!aC!!!!!@"$!aD!.!!!@"%!aE!!!!!@"%!aF!.!!!@"%!aG!!!!!@"%!aH!.!!!@"$!aI!!!!!@"$!aJ!.!!!@"$!aK!!!!!@"$!aL!.!!!@"$!aM!!!!!@"$
!aN!.!!!@"$!aO!!!!!@"$!aP!+!!!C"#!aQ!!!!!C"#!aR!+!!!C"#!aS!!!!!C"#!aT!+!!!C"#!aU!!!!!C"#!aV!+!!!C"#!aW!!!!!C"#!b$!!!"!7")!b%!7!"!7")
!bG!!!!!:"9!bH!!!!!:"9!bi!9!!!d".!bj!9!!!d".!bk!9!!!d".!bl!9!!!d".!bm!9!!!d".!c5!!!!!d".!c6!!!!!d".!c7!!!!!d".!c8!!!!!d".!c9!!!!!d".
!cY!8!"!e"-!cZ!8!"!e"-!c^!8!"!e".!c_!8!"!e".!c`!8!"!e".!cp!Z!"!v""!cq!Z!"!v""!d#!!!"!e"-!d$!!!"!e"-!d%!!!"!e".!d&!!!"!e".!d'!!!"!e".
!d7!J!"!v""!d8!J!"!v""!i%!$!"!H"9!i-!#!"!H"9!i/!!!!!M"+!i3!!!!!M"+!jb!$!"!H"9!jc!$!"!H"9!jd!!!!!M"*!je!!!!!M"*!jg!$!"!H"9!jh!!!!!M"*
!ji!!!!!M"*!jn!#!"!H"9!jo!#!"!H"9!jp!!!"!M"+!jq!!!!!M"*!js!#!"!H"9!jt!!!!!M"*!ju!!!!!M"*!k)!"!"!K")!k*!"!"!K")!nu!'!!!3"4!nw!#!!!3"4
!oH!!!!"K"K!oI!!!!"K"K!oJ!!!!"K"K!oh!%!!!F""!ov!%!!!F""!q.!(!"!C"!!q@!"!!!K"^!xV!%!!!A"G!xt!%!"!E"&!xu!!!"!G"&!x|!&!!!B"!!x}!(!!!B"!
!z2!)!!!E"!!z3!"!!!E"!!z4!"!!!Y"&!z5!.!!!Y"&!zO!)!"!D"&!zP!*!"!D"&!zQ!!!"!L"%!zR!)!"!D"&!zS!+!"!B"&!zT!%!"!H"%!zV!!!!!I"$!zW!!!!!G"(
!zX!!!!!K"-!};!!!!"!!~!}Q!%!!!F""!}g!%!!!F""!}n!!!"!:"-!}o!4!"!:",!}p!!!"!:",!}q!"!"!:",!}r!!!"!9",!}s!:!"!:",!}t!!!"!9"-!}u!!!"!:",
!}v!4!"!:",!}w!:!"!:"-!}x!4!"!:",!}y!!!"!:"-!}z!4!"!:",!}{!!!"!:",!}|!4!"!:",!}}!'!"!:",""9!"!!!V"!""b!(!!"%!C""t!!!!!i#(""u!!!!!i#)
"#{!!!!!P"L"#|!!!!!O"L"#}!"!!!P"L"#~!!!!!O"L"$C!6!"!8"."$D!6!"!8"."$E!!!"!9"4"$F!!!"!9"2"$G!!!"!M"4"$H!!!"!M"1"$c!!!"!M"*"$d!!!"!M"*
"$e!6!"!8"+"$f!6!"!8"+"$g!!!"!8")"$h!!!"!8"*"%!!,!"!B"6"%"!,!"!B"6"%#!!!"!A"6"%$!!!"!A"6"%%!-!"!@"5"%&!-!"!@"5"%'!"!"!@"6"%(!"!"!@"6
"%1!4!"!:"-"%2!4!"!:"-"%3!!!"!9"."%4!!!"!9"."%5!!!"!9"."%6!!!"!9"."%7!5!"!9"."%8!5!"!9"."%A!!!"!>";"%B!!!"!>";"%C!0!"!>";"%D!0!"!>";
"%^!!!"!@"5"%_!.!"!@"4"%`!!!"!M"2"&7!%!"!K"%"&8!&!"!A"""&9!(!"!C"&"&K!$!""S"j"&L!'!""O"w"&M!.!""I"s"&N!*!""V"s"(f!!!"!O"9"(g!$!"!Q"&
")-!!!"!M#,").!!!"!M#%")/!!!"!M"p")0!!!"!M#&")1!!!"!M#0")2!!!"!A"3")>!!!!!L"!")@!!!"!M"m")A!7!!!7"G")B!!!"!M"m")C!!!"!M"m")D!!!"!M"m
")E!!!"!M"m")F!!!"!M"m")G!!!"!M"m")H!7!!!7"G")I!7!!!7"G")J!7!!!7"G")K!7!!!7"G")L!7!!!7"G")M!7!!!7"G")N!!!"!7"E")O!!!"!M"m")P!!!"!M"m
")Q!!!"!M"m")R!!!"!M"m")S!!!"!M"m")T!!!"!M"m")U!!!"!M"m")V!!!"!7"E")W!!!"!7"E")X!!!"!7"E")Y!!!"!7"E")Z!!!"!7"E")^!!!"!7"E")j!$!!!A"&
"*/!4!"!;"0"*0!4!"!;"0"+Y!3!"!;"/"+Z!!!"!;"/"+^!!!"!<"/"+_!3!"!;"0"+`!#!"!;"/"+a!3!"!;"/"+v!$!""G"K"+w!!!""G"K",K!.!"!a""",L!4!"!U".
",M!9!"!R"-",N!:!"!K"*",O!5!"!P"'",P!,!""#"@",Q!0!"!}"G",R!4!""""F",S!2!""$"Q",T!5!""""L",U!D!"!_"4",V!C!"!_"1",W!"!!"B"W",X!!!!"B"T
",Y!!!!"B"U",Z!!!!"B"T",^!!!!":"V",_!4!""%"e",`!.!""'"d",g!!!!!L".",h!3!!!;"-",i!"!"!;".",m!!!!!S"t",n!G!!!S"t",w!"!!!L"-",x!3!!!;".
",y!!!!!:"/"-!!!!"!>"1"-"!0!"!>"1"-%!,!"!B"1"-&!!!"!B"1"-+!,!"!B"1"-,!!!"!B"1"-1!!!!!O#1"-2!!!"!O#'"-3!!!"!O"o"-4!!!"!O"_"-5!#!"!M"J
"-6!!!!!O"U"-8!!!!!O#0"-9!!!!!O"T"-;!!!"!O#'"-<!!!"!O"o"-=!!!"!O"_"->!!!"!N"J"-E!%!"!G"&"-F!%!"!G"&"-G!#!"!G"'"-H!#!"!G"'"-I!%!"!G"&
"-J!%!"!G"&"-K!#!"!F"'"-L!#!"!F"'"-O!!!"!A"*"-P!-!"!A"*"-Q!8!"!N"""-R!!!"!C"""-S!,!"!B"!"-T!.!"!@"%"-U!"!"!@"%"-V!!!"!M"!"-w!!!!!F")
"-y!+!!!E"("-{!!!"!A"6"-|!!!"!A"6"-}!!!"!C"6"-~!.!"!A"!".!!!!"!C"6".#!,!"!B"6".$!,!"!B"6".%!-!"!C"6".&!"!"!A""".'!-!"!C"6".(!"!"!A"#
".)!"!"!9".".*!"!"!9".".+!!!"!;".".-!!!"!:"."./!5!"!:"-".0!6!"!:"-".1!5!"!:"-".3!5!"!:"-".5!!!"!;"0".6!!!"!;"0".7!!!"!="0".9!!!"!="0
".;!3!"!;"0".<!3!"!;"0".=!3!"!;"0".?!3!"!;"0".A!!!"!;"0".B!!!"!;"0".C!!!"!="0".E!!!"!="0".G!3!"!;"0".H!3!"!;"0".I!3!"!;"0".K!3!"!;"0
".M!!!"!;"0".N!!!"!;"0".O!!!"!="0".Q!!!"!="0".S!5!"!;"0".T!5!"!;"0".U!5!"!;"0".W!5!"!;"0".X!!!"!<"/".Y!!!"!<"/".Z!!!"!>"/".`!!!"!>"/
".b!2!"!<"/".c!2!"!<"/".d!2!"!<"/".f!2!"!<"/".h!!!"!;"0".i!!!"!;"0".j!!!"!;"0".k!'!"!G",".l!!!"!M"-".m!!!"!G"+".n!!!"!M"-".o!!!"!D"*
".p!$!"!>"1".q!!!"!M""".r!!!"!M""".s!$!"!D":".t!*!"!D"+".u!-!"!>"3".v!1!"!6"<".w!!!"!8"+".x!1!"!8"<".y!-!"!>"G".z!'!"!D"8".{!(!"!6"<
".|!6!"!8"-".}!&!"!8"<".~!$!"!>"G"/!!1!"!-"B"0G!!!!"P!M"32!!!"!="0"34!!!!!Q"3"36!3!"!;"0"37!3!"!;"0"38!3!"!;"0"3:!3!"!;"0"3O!6!"!`"N
"3P!7!"!n"F"3Q!"!""?"S"3R!!!""C"S"3S!%!"">"k"3T!"!""B"c"3U!"!""B"M"3V!!!!!Q"C"3X!I!!!Q"B"3z!!!"!L"."3{!4!!!<"2"3|!!!"!N"/"3}!!!!!="3
"3~!#!"!M"/"4#!5!"!9"."4&!!!"!:"."4_!"!"!L"."4`!4!!!<"2"4a!!!"!N"/"4b!!!!!="3"4c!#!"!M"/"4i!2!"!<"-"4l!!!"!;"."6_!!!"!_"/"6`!4!"!Z"-
"6a!!!"!_"."6b!/!"!`"/"6c!!!"!a")"6d!(!"!`"'"6g!!!"!Z"&"6h!-!"!X"#"6i!1!"!X"3"6j!2!"!V"3"7H!,!!!u"'"7U!!!"!M"-"7X!!!"!:"-"7^!!!"!:"-
"7_!4!"!:"-"7b!4!"!:"-"7c!!!"!L"-"7d!!!"!:"-"7e!!!!!:"-"7f!4!!!:"-"8!!3!!!i"Y"8"!!!!!i"Y"8%!"!"!L"."8+!3!!!:"."8.!!!"!:"."8/!!!"!;"/
"80!3!"!;"/"83!"!"!L"."86!!!"!:"."89!3!"!:"."8:!"!"!:"-"8;!3!"!:"-"9`!,!!!u"'"9b!,!!!u"'"9}!!!!!M".":"!4!!!:".":%!!!!!:".":+!!!!!M".
":.!4!!!:".":4!!!!!:".":7!4!!!:"."::!!!!!:".":=!!!!!M".":x!!!!!Q"E":y!I!!!Q"E";!!4!!!:".";$!!!!!:".";'!!!!!M".";(!!!!!Q"E";)!I!!!Q"E
";*!!!"!@"5";+!!!"!@"5";,!.!"!@"4";-!.!"!@"4";.!!!"!A"4";/!!!"!A"4";0!!!"!A"4";1!!!"!A"4";2!-!"!A"5";3!-!"!A"5";4!-!"!A"5";5!-!"!A"5
";6!!!"!?"0";7!!!"!?"0";8!!!"!?"0";9!!!"!?"0";:!!!"!?"0";;!1!"!="/";<!1!"!="/";=!1!"!="/";>!1!"!="/";?!1!"!="/";@!!!"!<"0";A!!!"!<"0
";B!!!"!<"0";C!!!"!<"0";D!!!!!<"0";E!3!"!;"/";F!3!"!;"/";G!3!"!;"/";H!3!"!;"/";I!3!"!;"/";i!!!!!M".";j!2!!!<".";l!!!!!<".";r!!!!!M".
";u!!!!!M".";v!!!!!<".";w!2!!!<".";y!!!!!M".";z!!!!!<".";{!2!!!<".";|!!!!!<".";}!2!!!<".";~!!!!!<"."<!!2!!!<"."<"!!!!!M"."<#!!!!!<".
"<$!2!!!<"."<%!!!!!M"."<&!!!!!<"."<'!2!!!<"."<(!!!!!<"."<)!2!!!<"."<*!!!!!<"."<+!2!!!<"."<4!!!"!<"."<6!!!"!<"."<8!4!"!:"+"<:!4!"!:"+
"<<!!!!!<"/"<>!!!!!;"/"<@!8!!!8"/"<B!5!!!;"/"<D!!!!!;"/"<F!!!!!;"/"<H!5!!!;"/"<J!5!!!;"/"<b!!!"!M"1"<e!!!"!M"1"<h!+!"!9"*"<k!,!"!8"*
"=j!(!"!F"'"=k!(!"!F"'"=l!(!"!F"("=m!(!"!F"("=n!(!"!F"("=r!#!"!U"!"=t!&!"!U"!"=v!!!"!N"8"=w!!!"!N"(">9!$!"!I"6">:!$!"!I"6">;!$!"!I"6
"><!!!"!I"6">=!!!"!I"6">>!!!"!I"6">U!(!"!F"'">V!(!"!F"'">W!(!"!F"(">X!(!"!F"(">Y!(!"!F"(">h!!!"!F"'">i!!!"!F"'">j!!!"!F"(">k!!!"!F"(
">l!!!"!F"("@>!3!!!;"0"@?!!!!!;"0"@@!!!!!;"0"@A!3!!!;"0"@B!3!!!;"0"@C!!!!!;"0"@o!3!!!;"0"@p!3!!!;"""@q!!!!!;"""@r!!!!!;"0"@u!!!!!M"0
"A%!3!!!;"0"A&!!!!!;"0"A'!3!!!;"0"A(!!!!!;"0"A)!3!!!;"0"A*!!!!!;"0"A+!3!!!;"0"A.!!!!!;"0"A3!!!!!M"0"AN!!!"!O"*"DJ!3!!!;"0"DK!!!!!;"0
"DL!3!!!;"0"DM!!!!!;"0"DN!3!!!;"0"DO!!!!!;"0"D_!6!"!N"4"D`!7!"!N"4"Da!7!"!M"5"Db!7!"!M"5"De!!!"!f"!"Df!6!"!g"!"Dh!!!"!L"%"Di!!!"!L"&
"Dl!"!"!K"#"Dm!!!"!L"""Dn!3!!!;"0"Do!3!!!;"!"Dp!!!!!;"!"Dq!!!!!;"0"Dt!!!!!M"0"E<!3!!!;"0"E=!!!!!;"0"E>!3!!!;"0"E?!!!!!;"0"E@!3!!!;"0
"EA!!!!!;"0"EB!3!"!;","EC!#!"!;"/"ED!1!!!="/"EE!!!"!;"6"Eb!3!!!;"0"Ec!!!!!;"0"Ed!!!"!:"."Ee!?!"!;"0"Ef!3!"!;"/"Eg!!!"!;"/"Eh!!!"!;".
"Ei!3!"!;"/"Ej!3!"!;"."Ek!!!"!;"6"El!!!"!:"-"Em!?!"!;"."F#!!!""&!e"F,!!!""%!s"Fc!3!!!;"0"Fd!3!!!;"%"Fe!!!!!;"%"Ff!!!!!;"0"Fi!!!!!M"0
"G-!!!"!|"-"G.!K!"!}"-"G5!(!"!^"%"G6!7!"!^"%"GE!3!!!:"/"GF!!!"!;"."JH!!!"!O#3"JI!!!"!O#$"JJ!!!"!O"h"JK!!!!!O"J"JM!!!!!O"z"JN!!!"!O"L
"JP!!!!!M"0"JQ!!!!!M"0"JR!!!!!M"0"JS!!!!!M"0"LS!)!"!="3"L^!%!"!E"."L_!'!"!A"."L`!!!!!M"K"La!!!!!M"K"Ld!2!"!<"/"Le!!!"!:"3"Lf!!!"!;"/
"Lg!4!"!<"/"Lh!%!"!B"5"Li!&!"!E"/"Ln!!!!!L#c"Lo!!!!!L#c"L}!3!"!;#y"L~!3!"!;#l"M!!!!"!:#m"M"!!!"!;#x"M#!"!"!5#5"M$!8!"!6#5"M%!"!"!W#o
"M,!!!"!M#y"M-!!!"!M#|"M.!3!"!;#y"M/!!!"!:#y"M0!!!!!M"""M1!!!!!M"%"M2!3!!!;"""M3!!!!!:"""M4!!!"!M#y"M5!!!"!M#|"M6!3!"!;#y"M7!!!"!:#y
"M8!!!"!M#y"M9!!!"!M#|"M:!3!"!;#y"M;!!!"!:#y"MI!!!!!;#z"MJ!3!!!;#y"MK!!!!!;#z"ML!3!!!;#y"MM!!!!!;#y"MN!3!!!;#z"MO!!!!!;#y"MP!3!!!;#z
"Mz!!!"!O"."N!!!!"!O"."N/!*!!!F","N0!!!"!O"#"N2!!!!!F","N3!!!"!O"""N5!!!!!O"K"N6!.!"!B"8"N7!)!"!P"3"N8!!!"!O"G"N9!"!"!N"3"N:!!!"!B"3
"N;!!!"!O"G"N<!-!"!P"3"N=!!!!!O"I"N>!"!"!N"2"N?!!!"!J"9"NM!!!"!J"#"NO!&!"!J"#"Nh!!!"!O%a"Ni!!!"!O%7"Nj!!!"!O$*"Nk!!!"!O#d"Nl!0!"!@"@
"Nm!!!"!O%^"Nn!!!"!O$u"No!!!"!O#r"Np!!!"!O#6"Nq!!!"!B"K"Nr!!!"!O%0"Ns!!!!!O$z"Nt!!!"!O$4"Nu!5!"!Q#e"Nv!!!"!O%0"Nw!!!"!O$b"Nx!!!"!O$:
"Ny!!!"!O#h"Nz!!!"!K"w"N{!!!"!O"a"N|!!!"!O"Y"N}!!!"!O"<"N~!*!"!F"3"O!!!!"!O"Z"O"!!!"!O"I"O#!!!"!O"("O%!!!"!O"_"O&!!!"!O"i"O'!!!"!O"b
"O(!!!"!O"J"O)!#!"!M","O*!!!"!S"S"O+!!!"!O"i"O,!!!"!O"N"O-!!!"!O"!"O/!!!"!O"$"O1!!!"!O"z"O2!!!"!O"X"O4!!!!!O"W"O5!!!"!M"5"O6!!!"!O"A
"O7!!!"!O"G"O8!!!"!O"E"O9!!!"!O"@"O:!/!!!A"&"O;!!!"!O">"O<!!!!!M"/"O=!!!"!O"X"O>!!!"!O"X"O?!!!"!O"H"O@!2!"!T"E"OA!!!"!V"Q"OB!!!"!O"B
"OC!!!"!O"*"OE!!!!!O"3"OH!!!"!O"X"OI!!!"!O"#"OK!!!"!O"E"O|!!!!!M"1"O}!3!!!;"1"O~!!!!!:"1"P!!!!!!M"1"P"!!!!!:"1"P#!!!!!:"1"P$!!!!!:"1
"P%!!!!!M"1"P&!!!!!M"1"P'!!!!!M"1"P(!3!!!;"1"P)!3!!!;"1"P*!4!!!:"1"P-!5!!!9#z"P.!!!!!M#{"P/!!!!!M#X"P0!!!"!O#u"P1!!!!!:#{"P2!!!!!M#z
"P3!!!!!M#^"P4!6!"!N#u"P5!"!""B"M"P6!-!""="W"P7!!!""J"G"P:!!!"!M"1"QT!!!"!:"2"QU!!!"!<")"QV!2!"!<"/"QW!!!"!:"2"QX!!!"!;"."QY!$!"!<"0
"QZ!3!"!;"0"Q^!!!!!;"7"Q_!!!"!;"."Q`!!!"!;"/"Qa!3!"!;"/"Qb!!!"!;"/"Qc!4!"!:","Qd!#!"!;"/"Qe!!!"!;","Qf!#!"!;"2"Qg!"!"!<"/"Qh!#!"!;"2
"Qi!!!"!;"/"Qj!?!"!;"2"Tr!!!!"F"F"U<!!!"!M"!"U?!(!"!F"'"U@!(!"!F"'"UA!(!"!F"("UB!(!"!F"("UC!(!"!F"("`M!!!!!M"0"`U!3!!!;"0"`V!3!"!;"1
"`W!!!!!<"0"`X!!!"!<"0"`Y!3!"!;"1"`Z!!!"!<"0"`^!2!!!<"0"`_!!!!!<"0"``!+!"!~"_"`a!/!"!2"4"`b!/!"!2"%"`c!!!"!L"#"`m!&!!!?"5"`n!(!!!A";
"`o!*!"!?"7"`p!%!"!?"7"`q!0!"!8"6"`r!.!"!8"6"`s!+!"!K"4"`t!"!"!K"4"`u!!!"!M"A"`v!!!"!J"A"`w!!!"!L"C"`x!$!"!J"4"a'!!!!!<"0"a(!1!!!<"0
"a+!-!"!5"'"a,!!!"!M"0"a/!!!"!M"0"aS!2!"!<"0"aT!!!"!<"0"aU!2!"!<"0"aV!!!"!<"0"aW!2!"!<"0"aX!!!"!<"0"aY!2!"!<"."aZ!!!"!;"-"a^!!!"!;"-
"a_!"!"!;"-"a`!3!"!;"-"aa!!!"!;"-"ab!"!"!;")"ac!!!"!<"0"ad!2!"!<"0"ae!!!"!<"0"af!2!"!<"0"ag!"!"!L"9"ai!$!"!4","ak!%!!!E"6"al!(!!!F"6
"b9!!!!!<"0"b:!2!!!<"0"b;!"!"!=","b<!!!!!<"*"b=!!!!!<"0"b>!7!!!>"/"b?!"!"!=","b@!!!"!>"+"bA!2!"!>"/"bB!:!!!<"0"bC!2!!!<"0"bD!!!!!<"0
"bE!2!"!>"/"bF!"!"!=","bG!2!!!<"0"bH!%!"!=","bI!!!"!;"-"bJ!3!"!;"-"bK!!!"!;"-"bL!!!"!<"("bM!!!"!;"-"bN!9!"!;"/"bO!!!"!;"-"bP!"!"!;"+
"bQ!3!"!<"."bR!:!"!;"("bS!3!"!;"-"bT!!!"!;"-"bU!3!"!<"."bV!!!"!;"-"bW!3!"!;"-"bX!$!!!="-"bY!!!"!L"9"bZ!$!"!4","b`!!!"!L"0"ba!-!""="W
"bb!!!!":"N"co!<!!!V"H"cp!8!!!Z"J"cq!5!!!`"L"cr!4!!!a"K"cs!4!!!a"J"ct!3!!!b"K"cu!3!!!b"I"cv!3!!!b"I"cw!3!!!b"M"cx!2!!!c"J"cy!1!!!d"I
"cz!0!!!e"I"c{!0!!!e"M"c|!0!!!e"M"c}!0!!!e"K"c~!*!!!k"J"d!!*!!!k"M"d"!,!!!i"J"d#!+!!!j"I"d$!+!!!j"F"d%!*!!!k"F"d&!)!!!l"B"d'!(!!!m"=
"d(!(!!!m"<"d)!/!!!f"3"d*!*!!!k"1"d+!/!!!f","d,!-!!!h"%"d5!1!!!d"!"d6!.!!!g"#"d7!.!!!g"'"d8!+!!!j"'"d9!*!!!k"'"d:!*!!!k"'"d;!*!!!k"(
"d<!+!!!j"'"dC!.!!!g"@"dD!)!!!l"@"dE!)!!!l"@"dF!(!!!m"@"dG!(!!!m"@"dH!(!!!m"@"dI!(!!!m"@"dJ!(!!!m"@"dK!(!!!m"@"dL!(!!!m"@"dM!(!!!m"@
"dN!(!!!m"@"dO!(!!!m"@"dP!)!!!l"@"dQ!,!!!i"@"dR!)!'!d"J"df!"!!!s"4"dg!!!!!t"4"dh!!!!!t"3"di!!!!!t"3"dj!!!!!t"3"dk!%!!!p"3"dl!%!!!p"3
"dm!$!!!q"4"do!#!!!r"4"dp!#!!!r"4"dq!"!!!s"4"dr!"!!!s"4"ds!(!!!m"4"dt!'!!!n"4"du!%!!!p"F"dv!%!!!p"F"dw!$!!!q"C"dx!#!!!r"?"dy!!!!!t"=
"dz!!!!!t";"d{!$!!!q"="d|!!!!!t"@"d}!#!!!r"B"d~!(!!!m"D"e!!%!!!p"D"e"!#!!!r"B"e#!"!!!s"D"e$!$!!!q"F"e%!!!!!t"."eE!'!!!n"""eF!'!!!n""
"eG!&!!!o"!"eO!5!!"#!t"eP!.!!"*!t"eQ!)!!"/!q"eR!%!!"3!q"eS!#!!"5!q"eT!#!!"5!r"eU!$!!"4!v"eV!'!!"1!y"eW!*!!".!y"eX!,!!",!y"eY!"!!"6!y
"eZ!!!!"7!y"e^!'!!"1!y"e_!+!!"-!y"e`!"!!"6!y"ea!#!!"5!y"eb!,!!",!y"ec!(!!"0!y"ed!!!!"7!y"ee!!!!"7!y"ef!,!!",!y"eg!+!!"-!y"eh!'!!"1!y
"es"^!!!"!""ew!_!!"!"""ex!Y!!"$"%"ey!V!!"'"("ez!N!!"/"0"e{!K!!"2"3"e|!,!!!i")"e}!2!!!c"%"e~!2!!!c"&"f!!/!!!f"'"f"!-!!!h"&"f#!-!!!h"&
"f$!/!!!f"&"f%!0!!!e"("f&!-!!!h")"f'!,!!!i")"f(!,!!!i"("f)!.!!!g")"f*!1!!!d"("f+!0!!!e"&"f,!1!!!d")"f-!2!!!c")"f.!3!!!b")"f/!1!!!d"(
"f0!/!!!f"%"f1!+!!!j"*"f2!*!!!k"*"f3!)!!!l"("f4!+!!!j"&"f5!,!!!i")"f6!-!!!h"&"f?!)!"".!c"f@!$!""9!e"fA!&!""5!d"fB!.!""%!`"fC!0!""!!O
"fD!.!""$!X"iU!1!!!>"`"iV!1!!!>"`"iW!0!!!?"a"iX!1!!!>"`"iY!1!!!>"`"iZ!0!!!?"a"i^!0!!!?"a"i_!0!!!?"`"i`!.!!!A"`"ia!1!!!>"`"ib!/!!!@"_
"ic!1!!!>"`"id!!!!!N"a"ie!!!!!N"`"if!!!!!N"`"ig!!!!!N"a"ih!!!!!N"a"ii!!!!!N"`"ij!!!!!N"`"ik!!!!!N"`"il!!!!!N"_"im!!!!!N"`"j,!!!!!7"3
"j-!!!!!7"3"j.!!!!!7"3"j/!!!!!7"3"j0!!!!!7"3"j1!!!!!7"3"j2!!!!!7"3"j3!!!!!7"3"j4!!!!!7"3"j5!!!!!7"3"j6!!!!!7"3"j7!!!!!7"3"j8!!!!!7"3
"j9!!!!!7"3"j:!!!!!7"3"j;!!!!!7"3"j<!!!!!7"3"j=!!!!!7"3"j>!!!!!7"3"j?!!!!!7"3"j@!!!!!7"3"jA!!!!!7"3"jB!!!!!7"3"jC!!!!!7"3"jD!!!!!7"3
"jE!!!!!7"3"jF!!!!!7"3"jG!!!!!7"3"jH!!!!!7"3"jI!!!!!7"3"jJ!!!!!7"3"jM!!!!!M"M"jN!!!!!M"M"jO!!!!!M"M"jP!!!!!M"M"jQ!4!!!;"O"jR!0!!!?"P
"jS!/!!!@"P"jT!-!!!B"Q"jU!2!!!="P"jV!1!!!>"R"jW!2!!!="Q"jX!2!!!="P"jY!2!!!="N"jZ!2!!!="O"j^!5!!!:"O"j_!4!!!;"N"j`!4!!!;"P"ja!6!!!9"N
"jb!"!!!M"M"jc!"!!!M"M"jd!"!!!M"M"je!"!!!M"M"jf!!!!!;"O"jg!!!!!?"P"jh!!!!!@"P"ji!!!!!B"Q"jj!!!!!="P"jk!!!!!>"R"jl!!!!!="Q"jm!!!!!="P
"jn!!!!!="N"jo!!!!!="O"jp!!!!!:"O"jq!!!!!;"N"jr!!!!!;"P"js!!!!!9"N"ju!1!!!>"`"jv!1!!!>"`"jw!1!!!>"`"jx!1!!!>"`"jy!1!!!>"`"jz!1!!!>"`
"j{!1!!!>"`"j|!1!!!>"`"j}!1!!!>"`"j~!1!!!>"`"k!!!!!!>"`"k"!!!!!>"`"k#!!!!!>"`"k$!!!!!>"`"k%!!!!!>"`"k&!!!!!>"`"k'!!!!!>"`"k(!!!!!>"`
"k)!!!!!>"`"k.!!!!!M$*"k/!!!!!M#-"k0!!!!!M"{"k1!!!!!M"q"k2!6!!!N"="k3!!!!!M$*"k4!!!!!M#Y"k5!!!!!M#v"k6!!!!!M#v"k7!!!!!M#f"k8!!!!!M#9
"k9!!!!!M#5"k:!!!!!M"}"k<!"!"!L"r"k=!!!"!M#+"k>!!!"!M$D"k?!!!"!M$w"k@!!!"!M$z"kA!!!"!M%6"kB!!!!!M%4"kC!!!"!M$k"kD!!!"!M$."kE!!!"!M#X
"kF!!!"!M#-"kG!!!"!M"I"kN!!!!!M$l"kO!!!!!M$W"kP!!!!!M$+"kQ!!!!!M#W"kR!!!!!M#W"kS!!!!!M#-"kT!!!!!M#-"kU!!!!!M"s"kV!!!!!M"="kX!!!!!M$s
"kY!!!!!M$m"kZ!!!!!M$G"k^!!!!!M#j"k_!!!!!M#8"k`!!!!!M"b"ka!!!!!G"B"kv!!!"!M"="kw!!!"!M"C"kx!!!"!G"4"kz!!!!!M"%"k|!*!"!D"8"k}!!!"!M"T
"k~!!!"!K"/"l"!!!"!N"6"l#!!!"!N"A"l%!%!"!I"*"l&!!!"!M"N"l'!!!"!M"J"l*!!!!!M"$"l,!*!"!D"8"l-!!!"!M"T"l.!!!"!K"/"l0!!!"!N"6"l1!!!"!N"A
"l3!%!"!I"*"l4!!!"!M"N"l5!!!"!M"J"l9!!!!!M$I"l:!!!!!M$W"l;!!!!!M$6"l<!!!!!M$8"l=!!!!!M$<"l>!!!!!M#v"l?!!!!!M#6"l@!!!!!M#i"lA!!!!!M#j
"lB!!!!!M#S"lC!!!!!M"J"lD!0!!!T"6"lE!!!!!M$i"lF!!!!!M$""lG!!!!!M#p"lH!!!!!M#m"lI!!!!!M#f"lJ!!!!!M#`"lK!!!!!M#m"lL!!!!!M#n"lM!!!!!C##
"lN!+!!!C#S"lf!!!!!M#*"lg!!!!!M#b"lh!!!!!M#V"li!!!!!M#S"lj!!!!!M#A"lk!!!!!M#N"ll!!!!!M#N"lm!!!!!M#Z"ln!!!!!M#J"lo!!!!!M#L"lp!!!!!M"|
"lq!!!!!M"`"lr!!!!!M"<"lt!!!!!M#*"lu!!!!!M"4"lv!!!!!M"<"lw!!!!!G">"mt!!!!!G"-"mu!!!!!M"H"mv!!!!!M"D"mw!!!!!M"S"mx!!!!!M"N"my!!!!!M"O
"mz!!!!!M"J"m{!0!!!T"+"m|!!!!!M"k"m}!!!!!M"Q"m~!!!!!M")"n%!!!!!M"_"n&!!!!!M"G"n'!!!!!I"0"n(!!!!!M"e"n)!!!!!M"`"n*!!!!!M"G"n+!*!!!D"/
"n,!!!!!M"s"n-!!!!!M"X"n.!!!!!M"+"n0!!!!!M"k"n1!!!!!M"g"n2!!!!!M"H"n6!!!!!M"l"n7!!!!!M"V"n8!!!!!H","n>!!!!!M"^"n?!!!!!M"k"n@!!!!!M"e
"nA!!!!!M"?"nF!!!!!M"9"nH!!!!!M"Z"nI!!!!!M"_"nJ!!!!!M"f"nK!!!!!M"f"nL!!!!!M"`"nM!!!!!M"`"nN!!!!!f"L"nO!!!!!M"f"nP!!!!!M"8"nQ!!!!!M""
"nV!!!!!M"#"nY!!!!!M"?"nZ!!!!!M"8"n`!!!!!M"?"na!!!!!M")"ne!!!!!M"o"nf!!!!!M"m"ng!(!!!F"9"nh!!!!!M"n"ni!!!!!M"1"p}!!!!!M"!"v/!)!!!K"'
"v5!!!!!K"'"v?!:!"!>"#"v@!)!"!;"$"vB!/!"!>"#"vC!C!"!;"$"vD!!!"!M"0"vE!@!"!<")"vF!?!!!<"'"vG!@!"!<")"vH!+!"!<")"vI!,!!!<"'"vJ!+!"!<")
"vO!?!!!<"'"vP!,!!!<"'"wI!1!!!>"`"wJ!2!!!="a"wK!1!!!>"`"wL!0!!!?"a"wM!0!!!?"a"wN!0!!!?"`"wO!.!!!A"`"wP!1!!!>"`"wQ!/!!!@"_"wR!1!!!>"`
"wq!1!!!>"`"wr!1!!!>"`"ws!1!!!>"`"wt!1!!!>"`"wu!1!!!>"`"wv!1!!!>"`"ww!1!!!>"`"wx!1!!!>"`"wy!1!!!>"`"wz!1!!!>"`"w{!!!!!>"`"w|!!!!!>"`
"w}!!!!!>"`"w~!!!!!>"`"x!!!!!!>"`"x"!!!!!>"`"x#!!!!!>"`"x$!!!!!>"`"x%!!!!!>"`"x&!!!!!>"`"x+!,!"!B#*"x,!'!"!G#-"x-!"!"!L#<"x.!"!"!L#?
"x/!!!!!^"k"x0!!!!!_"k"x1!.!!!_"k"x2!/!!!^"k"x3!!!!!u"!"x4!!!!!u"!"x5!(!!!u"!"x>!!!!!9"%"xB!(!!!u"!"xC!!!!!M$Z"xD!,!"!,"r"xE!!!!!M#f
"xF!!!!!M$Z"xG!!!"!M#R"xH!!!"!?"u"xV!"!"!6#&"xW!!!!!M#e"xX!!!!!M$Z"xY!!!"!M#9"xZ!!!"!-"n"x`!!!!!M"+"xa!!!!!M$Z"yY!!!!!M$Z"y_!!!!!M$Z
"y`!!!!!M"+"yb!A!"!-"n"yc!!!"!M#9"yd!!!!!M$Z"ye!!!!!M#e"yf!7!"!,"r"yp!!!"!M#9"yq!!!!!M$Z"yr!!!!!M#e"ys!7!"!6#&"yt!/!"!?"u"yu!!!"!M#R
"yv!!!!!M$Z"yw!!!!!M#f"yx!!!"!L#<"yy!!!"!L#?"yz!!!"!B#*"y{!!!"!K#*"z(!'!"!G","z)!!!"!M"-"z*!!!"!G"+"z+!!!"!M"-"z,!!!"!D"*"z-!$!"!>"1
"z.!!!"!M"""z/!$!"!D":"z0!*!"!D"+"z1!-!"!>"3"z2!1!"!6"<"z3!!!"!8"+"z4!1!"!8"<"z5!-!"!>"G"z6!'!"!D"8"z7!(!"!6"<"z8!6!"!8"-"z9!&!"!8"<
"z:!$!"!>"G"z;!1!"!-"B"z<!!!"!M"""}H!"!!!J"""}I!!!!!J"""}_!*!!!7"G"}`!)!!!;"F"}b!%!!!9"*"}h!)!!!;"!"}n!/!!!9"*"~h!!!!!;"5"~i!0!!!<"5
"~j!!!!!<"5"~k!!!!!;"5"~l!0!!!<"5"~m!!!!!;"5"~n!1!!!;"5"~o!!!!!<"5#!+!"!#!K"%#!~!!!!!;".#"!!1!!!<"/#""!!!!!;"/#"#!!!!!;"/#"$!1!!!<".
#"%!!!!!;"/#"&!1!!!<"/#"'!!!!!;"/#"(!!!!!="3#")!!!!!="2#"*!!!!!="2#"+!/!!!/"##",!/!!!>"3#"-!/!!!>"2#".!/!!!>"2#"/!!!!!L">#"0!!!!!L"8
#"1!!!!!L"/#"2!!!!!L"8#"3!'!!!>"4#"4!0!!!="/#"5!'!!!?")#"6!!!!!="/#"7!!!!!L"1#"8!/!!!>"2#"9!!!!!="2#"@!!!!!K"d#"A!!!!!M#&#"B!!!"!L#+
#"C!!!#!M#%#"Y!!!"!M"I#"g!2!!!>"1#"h!!!!!>"1#"i!2!!!>"1#"j!!!!!>"1#"k!2!!!>"1#"l!!!!!>"1#"m!2!!!>"1#"n!!!!!>"1#"q!!!!!O"1#"t!2!!!-"!
#"w!1!!!>"1#"x!!!!!>"1##'!&!!!0"###(!7!!!1"###.!!!!!<"/##/!/!!!<"/##0!!!!!K"/##1!0!!!<"/##2!!!!!;"/##3!/!!!<"/##4!!!!!<"/##I!!!!!?"2
##J!0!!!?"2##K!"!!!>"1##L!1!!!>"1##M!"!!!>"1##N!1!!!>"1##O!1!!!>"1##P!"!!!>"1##U!1!!!/"!##Y!!!!!>"1##Z!1!!!>"1##a!!!!!N"1##e!+!!!B"-
##f!)!"!C"J##g!!!!!A"-##h!!!"!C"J##~!!!!!:"-#$!!3!!!:"-#$"!!!!!9"-#$#!!!!!9".#$$!3!!!:"-#$%!!!!!9"-#$&!2!!!:"-#$'!!!!!9"-#$-!!!!!9"-
#$.!2!!!;".#$/!!!!!:".#$0!!!!!9".#$1!2!!!;".#$2!!!!!9".#$3!3!!!:"-#$4!!!!!:".#%n!!!!!O"%#%p!!!!!O"*#%v!!!!!O"*#%x!!!!!O"&#%}!!!!!O":
#%~!!!!!O">#&!!!!!!O"<#&"!!!!!O"C#&#!!!!!O">#&$!!!!!O"E#&%!!!!!O"I#&&!!!!!O"L#&'!!!!!O":#&(!!!!!O"H#&)!!!!!O"D#&*!!!!!O"L#&+!!!!!N"D
#&,!!!!!O"L#&-!!!!!O"L#&.!!!!!O"K#&p!"!"!L"9#&s!!!!!P"$#'^!!!!!O"A#'_!!!!!O"A#'`!"!!!N"A#'a!!!!!N"A#'b!!!!!A"1#'c!!!!!A"1#'d!!!!!N"<
#'e!!!!!K";#'f!!!!!N"<#'l!-!!!7"##'o!!!!!O"6#'p!!!!!O"6#'q!!!!!O"9#'r!!!!!O"0#'s!!!!!O";#'t!!!!!O"9#'v!-!!!7"+#(.!!!!!G"5#(/!!!!!H"*
#(2!!!!!H"*#(3!!!!!G"5#(<!-!!!C"6#(=!!!!!C"6#(>!-!!!C"6#(?!!!!!C"6#(B!-!!!C"6#(C!!!!!C"6#(F!-!!!C"6#(G!!!!!C"6#(H!-!!!C"6#(I!!!!!C"6
#(J!-!!!C"6#(K!!!!!C"6#(c!"!!!;",#(d!1!!!;",#(e!!!!!;",#(f!!!!!;"/#(g!"!!!;"/#(h!1!!!<"/#(i!!!!!;"/#(j!!!!!;"/#(k!1!!!<"/#(l!!!!!;".
#(m!0!!!;",#(n!!!!!;",#(o!1!!!<"/#(p!!!!!;"/#(q!0!!!;"/#(r!!!!!;"/#)=!!!!!J"'#)>!"!!!K"'#)G!!!!!M"?#)J!!!!!L"+#)K!!!!!L">#)N!!!!!L"+
#)O!'!!!F"o#)P!!!!!I"=#)Q!!!!!L"V#)R!!!!!L"7#)S!!!!!E"o#)T!!!!!K"V#)U!#!!!J"=#)V!!!!!L"7#)Z!-!!!C"6#)^!!!!!C"6#)_!-!!!7"+#)d!!!!!O"6
#)e!!!!!O"6#)m!!!!!O"9#)n!!!!!O"9#)o!"!!!M"+#)p!"!!!M"+#)q!!!!!A"(#)r!/!!!A"(#)u!!!!!C"-#)v!-!!!C"-#)w!-!!!C"6#)x!!!!!C"6#)y!-!!!7"+
#,f!5!"!5"%#,g!5!"!5"%#,h!5!"!5"%#,i!5!"!5"%#,j!'!"!5"%#,k!'!"!5"%#,l!'!"!5"%#,m!'!"!5"%#-$!4!!!7"_#-%!5!"!9"b#-&!$!!!I"o#-'!"!"!L"s
#-(!%!!!F"P#-)!%!"!H">#-*!%!"!H"Q#-+!%!"!H"Q#-.!$!!!F"P#-/!"!!!H"?#-0!"!!!H"R#-1!"!!!H"R#-4!!!!!B"I#-5!#!"!B"L#-6!"!"!B"F#-:!-!!!B"L
#-;!-!"!B"H#-<!-!"!B"B#-=!2!!!1"2#-E!!!!!H"{#-F!%!!!H"v#-G!.!"!;"n#-M!"!!!M"{#-N!"!"!M"v#-O!C!K!,"9#-P!6!<!-";#-Q!$!!!7"_#-R!"!"!:"b
#-S!&!!!I"x#-T!#!"!L"s#-U!!!!!I",#-X!&!!!D"t#-Y!&!!!D"u#.>!)!!!Z"0#.?!$!!!Y"0#.L!%!!!f"/#.M!!!!!f"/#/)!'!!!A"O#/*!'!!!A"H#//!'!"!L"-
#/0!"!!!L"(#/5!"!!!M"6#/6!#!!!O"6#/7!&!"!O"D#/8!"!"!P"6#/9!"!!!O"+#/<!&!!!O"+#/=!#!!!P"G#/>!#!!!P"S#/?!"!(!O"a#/@!&!!!O"P#/A!$!"!N""
#/C!%!"!J"-#/D!#!!!O"D#/E!&!"!O"D#/F!&!"!O"Y#/G!&!#!P"R#/H!"!?!O"5#/I!"!"!O"%#/L!%!!!J"C#/M!"!;!P"7#/N!"!"!P".#/O!#!"!N"1#/P!"!"!O"#
#/R!&!"!E"(#/U!"!!!O"*#/V!#!-!P"'#/W!"!"!O")#/X!#!"!O"##/g!*!"!E""#/q!#!!!H"!#/u!%!"!P"*#/v!"!"!O")#/y!"!"!O""#0*!!!"!N"Y#0+!!!"!N"Y
#0-!!!-!O"J#0.!"!%!M"D#02!5!!!8";#03!'!!!F"R#04!'!"!B"E#05!4!!!9"-#08!!!!!N"0#0>!!!!!N"0#0Q!"!"!D"'#0U!"!!!O"&#0V!"!"!K""#0g!"!!!K"+
#0h!"!!!M"&#0n!"!!!O"/#0o!%!!!O"=#0p!#!!!O"A#0q!"!/!H"&#0v!%!$!P"'#0w!"!"!O"D#0x!#!1!O"O#0y!"!!!O"A#0~!$!"!O"7#1!!"!"!P"N#1"!#!"!O"I
#1#!#!!!L"8#1)!%!"!O"F#1*!"!"!O"V#1+!&!"!O"M#1,!"!#!H"<#11!"!"!O"=#12!#!%!O"L#13!"!7!O".#14!#!"!I"'#19!$!"!P"##1:!"!"!O"'#1@!-!"!A"$
#1A!,!"!C"$#1Z!"!)!K",#1^!"!)!K",#2"!,!!!C"0#2'!!!!!C"0#2(!,!!!C"1#2)!!!!!C"1#24!,!!!C"7#25!,!!!C"6#26!,!!!C"7#27!,!!!C"##28!!!!!C"#
#29!!!!!C"7#2:!!!!!C"6#2;!!!!!C"7#2<!,!!!7"+#2>!!!!!C"6#2?!,!!!C"6#2@!!!!!O"7#2A!!!!!9"*#2B!3!!!:"&#2C!!!!!9"&#2D!!!!!<"&#2E!3!!!:"&
#2F!!!!!9"'#2G!2!!!;"$#2H!!!!!9"&#3-!$!!"#$@#3.!$!!"#$@#3/!$!!"#$@#30!$!!"#$@#31!$!!"#$@#32!$!!"#$@#33!$!!"#$@#34!$!!"#$@#35!$!!"#$@
#36!$!!"#$@#37!$!!"#$@#38!!!!!M"0#39!3!"!;"0#3C!!!"!D"v#3D!-!"!B"t#4+!,!!!C"7#4-!,!!!C"##4.!,!!!C"0#4/!,!!!C"6#40!,!!!C"6#41!,!!!B"0
#42!,!!!B"6#44!!!!!C"0#46!!!!!C"##47!!!!!C"7#48!!!!!C"6#49!!!!!C"6#4:!!!!!B"6#4;!!!!!B"0#4=!&!!!C"t#4@!$!!!@"=#4A!%!!!E"?#4B!'!!!E"8
#4C!$!!!G"8#4K!-!"!5"6#4L!!!#!:"=#4M!!!"!A"R#4N!!!"!N#g#4O!!!"!I%.#4P!!!"!I$w#4Q!!!"!I#E#4R!'!"!H"(#4T!!!"!N#y#4U!!!"!N%?#4V!!!"!N%*
#4W!"!$!M#O#4Y!!!"!>"%#4Z!!!"!N#T#4^!!!"!N$8#4_!!!"!N$"#4`!)!$!F#9#4a!%!"!C"N#4b!!!"!N#@#4c!'!"!H#0#4d!$!"!K"E#4e!"!"!G"a#4f!+!"!D"Z
#4i!!!"!N$q#4m!!!"!K"A#4n!-!"!8"L#4o!0!"!?"D#4p!!!"!I#u#4q!!!"!I%;#4r!!!"!I%%#4s!!!"!N#S#4u!!!"!8"+#4v!!!"!N#c#4w!!!"!N%'#4y!!!"!N#<
#4{!6!"!9"%#4|!'!"!H#D#4}!!!"!N#{#4~!!!"!N#i#5!!!!"!L#$#5"!:!#!5"K#5#!%!"!J#.#5$!!!"!N"w#5%!'!#!?";#5&!4!=!;"9#5'!"!6!G"5#54!%!!!A"B
#55!$!!!@"@#56!%!!!@"1#57!(!!!=";#5:!(!!!@"1#5;!(!!!@"@#5<!'!!!A"B#7#!!!"!N%'#7'!-!"!5"c#7(!4!"!;"?#7)!-!"!B"5#7*!!!"!N#^#7+!%!"!J%(
#7,!%!"!J%;#7-!%!"!J#m#7.!!!"!G"(#7/!'!"!8"3#70!!!"!N#I#71!!!"!N$s#73!!!"!L#V#76!!!"!N#-#77!!!"!N#l#78!!!"!N#~#79!!!"!E#9#7:!&!"!D"=
#7;!!!"!N"z#7<!!!"!G#.#7=!!!'!J"E#7>!&!"!G"+#7?!!!"!C"=#7A!!!"!N$8#7B!*!"!8"-#7C!!!#!>"J#7D!!!#!8"##8'!)!!!D#!#8(!"!"!N"-#8*!!!!!E#"
#8+!!!!!D#!#8,!!!"!N"-#8.!)!!!E#"#8/!#!"!L"?#80!%!"!J#M#81!!!#!N#b#82!!!$!G#?#83!!!"!4"M#86!%!"!J$y#87!!!"!N%-#8:!!!"!N$%#8;!!!"!I#3
#8<!!!"!:"a#8>!%!"!J%.#8?!!!"!N%?#8@!!!"!N#?#8A!&!"!G"l#8E!!!"!N#_#8F!!!"!N#h#8G!"!"!M#H#8H!)!"!?"e#8J!6!"!9")#8K!/!"!@"8#8h!!!"!?"O
#8i!!!"!=$=#8j!!!"!G$G#8n!'!"!D"j#8o!!!"!4"w#8p!!!"!E$k#8q!!!"!4$W#8r!%!"!="l#8s!!!"!5"S#8t!#!"!E"d#9"!$!"!G"##9#!$!"!G"##94!"!"!W"(
#95!"!"!W"(#9g!D!"!|"A#9h!!!"!|"@#:c!&!"!@":#:d!&!"!C"*#:m!&!"!@"W#:n!&!"!C"A#:w!)!"!@":#:x!&!"!C"*#;#!)!"!@"V#;$!&!"!C"A#;-!!!"!N",
#;.!!!"!N",#;/!!!"!N",#;0!!!"!C"(#;1!!!"!N",#;2!)!"!F"1#;3!!!"!N",#;4!!!"!N",#;5!!!"!N",#;6!!!"!N",#;7!!!"!F"$#;8!!!"!N",#;9!+!"!D".
#;:!!!"!N",#;;!!!"!N",#;<!!!"!N",#;=!!!"!N",#;?!!!"!N",#;@!'!"!H"&#;A!!!"!N",#;B!!!"!N",#;C!!!"!N",#;D!!!"!N",#;E!!!"!D",#;F!!!"!N"*
#;G!*!"!D"$#;H!!!"!N",#;I!!!"!N"5#;J!!!"!N",#;K!!!"!N",#;L!!!"!F"(#;M!!!"!N",#;N!*!"!E"(#;O!!!"!N",#;P!!!"!N",#;Q!!!"!N",#;R!!!"!N",
#;T!!!"!N",#;U!(!"!G"%#;V!!!"!N",#;W!!!"!N",#;X!!!"!N",#;Y!!!"!N",#;Z!!!"!E"*#;^!!!"!N"/#;_!+!"!D"-#;`!!!"!N",#;a!!!"!N",#;b!!!"!N",
#;c!!!"!N",#;d!!!"!A".#;e!!!"!N"/#;f!)!"!F"0#;g!!!"!N",#;h!!!"!N",#;i!!!"!N",#;j!!!"!N",#;k!!!"!A"=#;l!!!"!N",#;m!-!"!B">#;n!!!"!N",
#;o!!!"!N"O#;p!!!"!N"O#;q!!!"!N"O#;r!!!"!C"K#;s!!!"!N"M#;t!-!"!B"Q#;u!!!"!N"O#;v!!!"!N"K#;w!!!"!N"J#;x!!!"!N"Q#;y!!!"!A"L#;z!!!"!N"a
#;{!-!"!B"P#;|!!!"!N"M#;}!!!"!N"M#;~!!!"!N"K#<!!!!"!N"P#<"!!!"!?"M#<#!!!"!M"b#<$!.!"!A"N#<%!!!"!N"L#<&!!!"!N"Q#<'!!!"!N"Q#<(!!!"!@"N
#<)!!!"!="J#<*!!!"!N"e#<+!/!"!@"N#<,!!!"!;"Q#<-!!!"!J"T#<3!!!"!L"8#<4!!!"!N",#<5!!!"!N",#<6!!!"!N",#<8!!!"!N",#<9!,!"!C"(#<:!!!"!N",
#<;!!!"!N",#<<!!!"!N",#<=!!!"!N"+#<?!!!"!N",#<@!.!"!A"##<A!!!"!N",#<B!!!"!N",#<C!!!"!N",#<D!!!"!N"$#<F!!!"!N"=#<H!!!"!N",#<I!!!"!N",
#<J!!!"!N",#<M!#!"!L">#<O!!!"!N",#<P!!!"!N",#<Q!!!"!N"(#<S!*!"!E"1#<T!!!"!N",#<U!!!$!N"1#<V!!!"!N"!#<Y!!!"!N">#<Z!!!"!N"2#<`!0!"!?"+
#<w!6!"!9"6#<x!!!"!9"0#=3!(!!!=#"#=9!)!"!A"9#=;!!!"!N#O#==!!!"!F"A#=@!!!"!N#c#=A!&!"!I"##=B!"!"!M"G#=E!!!"!L#T#=F!!!$!N#r#=G!!!"!I"C
#=H!&!"!E"+#=I!!!"!G#-#=J!!!"!N$'#=K!!!"!N$u#=L!&!"!I"*#=N!$!"!K#Q#=O!!!"!N$l#=P!'!"!H%o#=Q!&!"!A$_#=R!&!"!I&(#=T!+!"!?%Y#=U!!!"!F#4
#=V!!!"!L$N#=W!+!"!A"3#=X!!!"!H#C#=Y!"!"!M"F#=^!!!"!G#&#=_!"!"!M$##=b!!!"!N#c#=c!)!"!=%$#=d!$!"!5#f#=e!-!"!B%.#=f!&!"!A#f#=h!'!"!H#2
#=j!'!"!H"P#=k!'!"!C"+#=s!!!"!C"5#=t!!!"!C"5#=u!!!"!C"5#=v!!!"!C"5#=y!,!"!C"5#=z!,!"!C"5#={!,!"!C"5#=|!,!"!C"5#>,!!!"!N"5#>-!!!"!N"4
#>.!,!"!8"*#>/!!!"!N"@#>0!!!"!C"5#>1!!!"!B"5#>2!!!"!C"5#>3!!!"!C"5#>4!!!"!C"5#>5!!!"!C"5#>6!,!"!C"5#>7!,!"!C"5#>8!,!"!C"5#>9!,!"!C"5
#>:!,!"!C"5#>;!,!"!C"5#>K!!!"!G"5#>L!)!"!=")#>M!%!"!J"5#>N!!!"!E"5#>O!*!"!E"5#>P!!!"!C"5#>Q!,!"!C"5#>`!!!"!N"5#>e!!!"!A"3#>f!.!"!A"3
#?(!4!!!7"$#?*!5!!!7"(#?,!5!!!7"(#?-!5!!!6"&#?.!5!!!6"&#?/!5!!!7"(#?1!"!!!8"$#?3!#!!!7"(#?5!#!!!8"(#?6!#!!!7"%#?7!#!!!7"(#?8!#!!!7"(
#?9!!!"!C"`#?@!!!"!N"P#?C!+!"!D",#?M!4!"!="'#?N!"!"!;"4#?T!%!*!N"`#?U!!!!!R"c#?V!!!!!R"`#?W!!!!!S"c#?X!!!!!Q"m#?Y!!!!!S"l#?Z!"!!!R"b
#?^!!!!!S"h#?_!!!!!R"i#?`!"!!!R"a#?a!!!!!Q"i#?b!!!!!Q"e#?c!!!!!Q"P#?d!"!!!P"X#@5!$!*!R"d#@6!"!!!S"g#@7!"!!!S"c#@8!"!!!Q"h#@9!"!!!T"n
#@:!!!!!S"p#@;!"!!!R"c#@<!"!!!R"m#@=!"!!!T"l#@>!"!"!R"c#@?!#!!!Q"n#@@!"!!!S"f#@A!"!!!R"T#@B!"!!!R"_#@E!(!!!G";#@F!)!$!F"S#@G!#!!!I"P
#@H!!!"!N"##@I!&!"!I"I#@J!!!"!N"b#@K!!!"!M"$#@L!!!"!N"%#@M!!!"!N"8#@O!!!"!M"!#@Q!!!"!N"U#@R!!!"!N"}#@S!!!e!N"(#@T!!!"!N"##@U!!!"!N"s
#@V!!!"!N#8#@X!!!"!N""#@Z!!!"!N";#@^!!!"!N"&#@_!!!!!N"'#@`!!!!!N"i#@a!!!"!J"O#@b!!!"!N"&#A)!(!!!G";#A*!)!$!F"S#A+!#!!!I"P#A,!!!"!F";
#A-!!!#!E"S#A.!#!!!I"P#A1!0!)!>"##A2!"!)!="##AA!#!$!9",#AB!$!#!8",#AC!!!#!:",#AD!5!#!:"-#AE!4!#!8"-#AF!4!$!9"-#Cu!!!!!I#'#Cv!!!!!:##
#Cw!3!!!;#"#Cx!!!!!:###Cy!!!!!9###Cz!2!!!;#"#C{!!!!!9###C|!2!!!;#"#C}!!!!!:#"#C~!!!!!;".#D!!1!!!<"-#D"!!!!!;"/#D#!!!!!;"/#D$!1!!!<".
#D%!!!!!;"/#D&!1!!!<"/#D'!!!!!;"/#D7!!!!!N"*#D8!"!!!L"*#D9!!!!!E"-#D:!%!"!I"0#D<!!!!!H"2#D=!!!#!>"+#D>!!!"!D"4#D?!!!"!9")#DD!!!!!M"+
#DE!!!!!N"(#DF!!!!!N"(#DK!!!!!L")#DL!!!!!N"+#DM!(!!!E".#DP!!!!!G"0#DQ!#!!!I"3#DR!'!"!F"4#DT!0!#!>"+#DU!4!"!9")#DV!)!!!C"6#DW!(!"!@"9
#DX!$!!!>":#DY!"!"!M"!#Dc!4!"!9"/#De!3!$!;"4#Df!)!"!D"=#Dl!1!"!<"?#Dm!"!"!M"*#Dr!1!#!<"9#Ds!!!#!N"'#Dv!)!"!D"?#Dw!!!$!N"(#Dy!3!$!;"3
#Dz!!!"!M"<#D|!$!!!>"8#D}!5!"!8"+#D~!(!"!@"6#E"!*!"!B"3#E$!*!!!F"2#E%!1!%!="$#E&!&!!!I"0#E(!!!!!J"-#E)!+!!!E")#E*!!!!!M">#E+!!!!!O"(
#E,!!!"!N"=#E-!"!!!N"'#E8!!!!!O"$#E9!!!!!O"$#E:!!!!!O"!#E;!!!!!O"'#EA!!!!!E")#EB!!!!!O"(#EC!#!!!M">#ED!!!"!M"<#EF!!!$!="$#EH!!!!!F"2
#EI!"!!!I"0#EJ!&!!!J"-#EN!!!!!N"&#EO!!!"!E"?#EP!!!#!;"2#ER!"!"!8"+#EX!!!2!N"(#EY!!!"!M"<#EZ!+!#!>"8#E^!%!"!@"6#E_!#!"!C"3#Eb!"!"!<"?
#Eg!!!"!M",#Eh!!!&!<";#Ej!!!!!M"0#Ek!!!#!;"5#En!!!"!D"?#Ep!!!!!C"7#Er!%!!!A";#Es!"!"!9"/#Et!+!"!>"9#Ev!!!!!O"7#Ew!+!!!E"8#Ex!+!!!E"8
#Ey!+!!!E"8#Ez!+!!!E"@#E{!!!!!E"8#E|!!!!!E"8#E}!!!!!E"8#E~!!!!!E"@#F!!!!!!N"2#F"!!!!!E"3#F#!+!!!E"3#F$!)!!!;",#F&!)!!!G">#F'!)!!!;"$
#Fr!"!"!M"!#Fs!!!"!O"-#F{!!!"!N"2#F|!"!"!N"?#G$!"!"!M"!#G%!"!"!N"2#G&!"!#!M"3#G'!"!"!N"?#G-!!!"!N"-#G.!!!"!M"?#G/!!!"!M"?#G0!!!"!N"?
#G6!!!!!N"0#G7!!!"!N"?#G8!!!!!N"?#G9!!!!!N"@#Gj!!!!!M"-#Gk!"!#!M"(#Gl!"!&!M")#Gs!!!"!N"<#Gt!"!"!M"@#Gu!!!"!O"3#Gv!"!#!M"%#G|!!!!!M"@
#G}!!!"!O"<#G~!"!!!M";#H!!"!"!M"7#H"!"!#!M"!#H'!!!!!M"?#H(!!!"!M"?#H)!!!#!M"?#H*!!!"!M"?#H+!!!#!M"-#H,!!!"!M"!#H5!!!!!M"0#H6!!!"!M"?
#H7!!!!!M"?#H8!!!!!N"@#H:!!!!!L">#H;!!!!!M"?#H<!!!!!M"?#H=!!!"!M"?#H>!!!"!M"/#H?!!!"!M"!#HH!"!!!M"-#HI!!!"!N"<#HJ!"!!!M"@#HK!!!!!N"?
#HQ!"!#!M"(#HR!"!"!M"@#HS!!!"!O"<#HT!"!"!N"?#HZ!"!"!M")#H^!!!"!O"3#H_!"!!!M";#H`!"!#!N"?#Hg!"!#!M"%#Hh!"!"!M"7#Hi!"!"!N"?#Hq!"!#!M"!
#Hr!"!#!N"-#H{!"!"!N"!#I9!!!!!M">#I:!!!!!N"?#I;!!!!!N"?#I<!!!"!N"?#I=!!!"!N"/#I>!!!"!N"!#IB!!!!!M"5#IC!"!!!M";#ID!!!!!N":#IE!!!"!N":
#IF!"!"!M"(#IK!!!!!M";#IL!"!"!M"3#IM!"!%!M"8#IN!!!"!N"8#IO!"!#!M"*#IT!!!!!N":#IU!"!%!M"8#IV!!!"!O"3#IW!"!#!M"7#IX!"!#!M"&#I`!!!"!N":
#Ia!"!"!N"8#Ib!"!#!M"7#Ii!!!"!M"(#Ij!"!#!M"*#Ik!"!#!M"&#JB!#!!!K"6#N8!!!!!;".#N9!1!!!<".#N:!!!!!;"/#N;!!!!!;"/#N<!1!!!<".#N=!!!!!;"/
#N>!1!!!<"/#N?!!!!!;"/#N@!!!!!:".#NA!3!!!:".#NB!!!!!9".#NC!!!!!:".#ND!3!!!:".#NE!!!!!9".#NF!2!!!;".#NG!!!!!9".#Nm!#!!!G$$#Np!.!!!B"5
#Nq!4!!!<"0#Nr!4!!!<"0#Ns!5!!!<"3#Nt!1!!!@"0#Nu!5!!!="0#Nv!!!!!O"5#Nw!!!!!B"2#Nx!.!!!B"6#Ny!.!!!B"6#Nz!.!!!B"6#N{!.!!!B"5#N|!.!!!B"6
#N}!.!!!B"5#N~!.!!!B"6#O!!.!!!B"6#O"!.!!!B"6#O#!.!!!B"5#O$!,!!!A"7#O%!!!!!B"5#O&!!!!!="0#O'!!!!!<"0#O(!!!!!@"0#O)!!!!!<"3#O*!"!!!<"0
#O+!-!!!5"(#O,!"!!!A"7#O-!!!!!B"6#O.!!!!!B"6#O/!!!!!B"6#O0!!!!!B"5#O1!!!!!B"6#O2!!!!!B"5#O3!!!!!B"6#O4!!!!!B"6#O5!!!!!B"6#O6!!!!!B"5
#O7!-!!!B"2#O8!"!!!A"7#O9!-!!!A"7#O<!/!!!4"*#O=!,!!!A"9#O>!"!!!A"9#O?!"!!!K"5#O@!,!!!7".#OA!"!!!K"7#OB!!!!!O"/#OG!!!!!8"+#OH!7!!!8"+
#OI!"!!!A"9#OJ!-!!!@"9#OK!"!!!@"9#OL!"!!!A"7#OM!,!!!A"7#ON!,!!!A"9#OO!"!!!B"7#OP!!!!!="/#OQ!3!!!="/#OR!,!!!A"7#OS!,!!!4"*#OT!!!!!="/
#OV!3!!!="/#OW!!!!!:"-#OX!3!!!:",#OY!!!!!:"-#OZ!!!!!9"-#O^!3!!!:",#O_!!!!!9",#O`!3!!!:",#Oa!!!!!:"-#d5!!!"!M"G#dN!!!"!N"n#dO!!!"!N"m
#dP!!!"!N"_#dQ!!!"!N"=#dW!!!"!N"4#dX!!!"!N"H#ds!!!"!N"n#dt!!!"!N"W#du!!!"!N"_#dv!!!"!N";#dy!!!"!?"0#dz!!!"!M"a#e3!!!"!N"N#e4!!!"!N"n
#e5!!!"!N"W#e6!!!"!N"u#e7!!!"!N"=#e9!!!$!4""#e:!!!"!F"J#e;!!!"!N"?#eL!!!"!N"+#eM!!!"!N"9#eN!!!"!N"a#eO!!!"!N"g#eP!!!"!N"t#eQ!!!"!N"s
#eR!!!"!N"_#eS!!!"!N"Z#eX!!!"!A"*#eY!!!"!D")#eZ!!!"!G"&#e^!!!"!H",#e_!!!"!I"-#e`!!!"!I")#ea!!!"!J"'#eb!!!"!J"-#ec!!!"!I".#ed!!!"!I"*
#ee!!!"!J"(#ef!!!"!I"-#eg!!!"!H".#eh!!!"!H"-#ei!!!"!G",#ej!!!"!F"5#ek!!!#!I"6#el!!!"!G"6#em!!!"!F"4#en!!!"!G"0#eo!!!"!J"1#ep!!!"!I"1
#eq!!!"!E"1#er!#!"!:"$#ew!!!"!M";#ex!!!"!N"Y#f2!!!"!N"n#f3!!!"!N"W#f4!!!"!N"`#f5!!!"!N"8#f9!!!"!N"G#fP!!!"!N"f#fQ!!!"!N"k#fR!!!"!N"Y
#fS!!!"!N"j#fT!!!"!N"4#fV!'!"!G"%#fW!!!"!N"H#fX!!!"!N"N#fm!!!"!N"K#fn!!!"!N"n#fo!!!"!N"j#fp!!!"!N"f#fq!!!"!N"g#fr!!!"!N"p#fs!"!"!M"q
#ft!,!"!C"-#fx!*!"!E"/#fy!'!"!H"7#fz!&!"!I"6#f{!%!"!J"?#f|!%!"!J"?#f}!$!"!K":#f~!$!"!K"6#g!!%!"!J"<#g"!%!"!J">#g#!$!"!K"9#g$!%!"!J"8
#g%!&!"!I">#g&!&!"!I"?#g'!'!"!H"9#g(!(!"!G"4#g)!%!"!J"=#g*!'!"!H"7#g+!(!"!G"0#g,!'!"!H"R#g-!$!"!K";#g.!%!"!J":#g/!)!"!F"9#g0!2!"!="7
#g1!:!"!5"%#g3!!!"!D"6#g4!!!"!L"/#g5!!!"!N"2#g6!!!"!N"5#g7!!!"!N":#g8!!!"!N":#gQ!!!"!N"d#gR!!!"!N"U#gS!!!"!N"F#gY!!!"!N"6#gZ!!!"!I"7
#g^!!!"!N"8#gv!!!"!N"W#gw!!!"!N"S#gx!!!"!N"G#g|!!!"!N"5#g}!!!"!N"B#h6!!!"!N"U#h7!!!"!N"V#h8!!!"!N"T#h9!!!"!M"W#h:!!!"!N"%#h<!'!"!G"'
#h=!!!"!M"2#h>!!!"!N"-#hO!!!"!M"8#hP!!!"!N"?#hQ!!!"!M"X#hR!!!"!N"p#hS!!!"!N"j#hT!!!"!N"_#hU!!!"!N"a#hV!"!"!M"I#h_!'!"!H"%#h`!%!"!J"$
#ha!%!"!J"*#hb!%!"!J"+#hc!$!"!K",#hd!$!"!K"&#he!%!"!J"-#hf!%!"!J"-#hg!$!"!K"/#hh!%!"!J"(#hi!&!"!I".#hj!&!"!I"0#hk!'!"!H"1#hl!(!"!G"/
#hm!%!"!J"4#hn!'!"!H"8#ho!(!"!G"0#hp!'!"!H"%#hq!$!"!K"%#hr!%!"!J"*#hs!)!"!F"0#ht!2!"!="3#hy!!!"!K"-#hz!!!"!N">#h{!!!"!N"T#i5!!!"!N"V
#i6!!!"!N"T#i7!!!"!N"F#i;!!!"!?"/#i<!!!"!M"b#iS!!!"!N"a#iT!!!"!N"R#iU!!!"!N"V#iV!!!"!N"F#iY!!!"!5")#iZ!!!"!F"Q#i^!!!"!N"Q#io!!!"!N"8
#ip!!!"!N"5#iq!!!"!N"a#ir!!!"!N"_#is!!!"!N"Z#it!!!"!N"a#iu!!!"!N"i#iv!!!"!N"X#i{!!!"!A",#i|!!!"!D"8#i}!!!"!G"7#i~!!!"!H">#j!!!!"!I"?
#j"!!!"!I"?#j#!!!"!J"7#j$!!!"!J"<#j%!!!"!I"<#j&!!!"!I">#j'!!!"!J"6#j(!!!"!I";#j)!!!"!H"=#j*!!!"!H";#j+!!!"!G"4#j,!!!"!F"6#j-!!!"!I"3
#j.!!!"!G"0#j/!!!"!F"E#j0!!!"!G"R#j1!!!"!J"4#j2!!!"!J"1#j3!!!"!E",#j;!!!"!N"G#jT!!!"!N"n#jU!!!"!N"m#jV!!!"!N"_#jW!!!"!N"=#j`!!!"!N";
#ja!!!"!N"Y#jy!!!"!N"n#jz!!!"!N"W#j{!!!"!N"`#j|!!!"!N"8#k"!!!"!N"G#k9!!!"!N"f#k:!!!"!N"k#k;!!!"!N"Y#k<!!!"!N"j#k=!!!"!N"4#k?!!!"!G"%
#k@!!!"!N"H#kA!!!"!N"N#kS!!!"!N"K#kT!!!"!N"n#kU!!!"!N"j#kV!!!"!N"f#kW!!!"!N"g#kX!!!"!N"p#kY!!!"!L"q#kZ!!!"!B"-#ka!!!"!D"/#kb!!!"!G"7
#kc!!!"!I"6#kd!!!"!I"?#ke!!!"!I"?#kf!!!"!J":#kg!!!"!J"6#kh!!!"!I"<#ki!!!"!I">#kj!!!"!J"9#kk!!!"!I"8#kl!!!"!H">#km!!!"!H"?#kn!!!"!G"9
#ko!!!"!F"4#kp!!!"!I"=#kq!!!"!G"7#kr!!!"!F"0#ks!!!"!G"-#kt!!!"!J"4#ku!!!"!I":#kv!!!"!E"9#kw!!!"!<"7#kx!!!"!4"$#k}!!!"!N"4#k~!!!"!N"H
#l8!!!"!N"n#l9!!!"!N"W#l:!!!"!N"_#l;!!!"!N";#l>!/!"!@"0#l?!!!"!N"a#lV!!!"!N"N#lW!!!"!N"n#lX!!!"!N"W#lY!!!"!N"u#lZ!!!"!N"=#l_!8!"!6"$
#l`!(!"!G"J#la!!!"!N"?#lr!!!"!N"+#ls!!!"!M"9#lt!!!"!N"d#lu!!!"!N"g#lv!!!"!N"t#lw!!!"!N"s#lx!!!"!N"_#ly!!!"!N"`#l~!-!"!B"*#m!!*!"!E")
#m"!'!"!H"&#m#!&!"!I",#m$!%!"!J"-#m%!%!"!J")#m&!$!"!K"'#m'!$!"!K"-#m(!%!"!J".#m)!%!"!J"*#m*!$!"!K"(#m+!%!"!J"-#m,!&!"!I".#m-!&!"!I"-
#m.!'!"!H",#m/!(!"!G"5#m0!%!"!J"6#m1!'!"!H"5#m2!(!"!G"Q#m3!'!"!H"0#m4!$!"!K"1#m5!$!"!K"1#m6!)!"!F"1#m7!2!"!:"$#m9!(!"!E"6#m:!!!"!N".
#m;!!!"!N"1#m<!!!"!N"4#m=!!!"!N"9#m>!!!"!N":#mW!!!"!N"d#mX!!!"!N"U#mY!!!"!N"F#mb!#!"!L"-#mc!!!"!N">#md!!!"!L"Q#m|!!!"!N"V#m}!!!"!N"T
#m~!!!"!N"F#n$!/!"!@"/#n%!!!"!N"b#n<!!!"!N"a#n=!!!"!N"R#n>!!!"!N"V#n?!!!"!N"F#nB!8!"!7")#nC!(!"!G"Q#nD!!!"!N"Q#nU!!!"!N"8#nV!!!"!M"5
#nW!!!"!N"a#nX!!!"!N"_#nY!!!"!N"Z#nZ!!!"!N"a#n^!!!"!N"i#n_!!!"!N"W#nd!-!"!B",#ne!*!"!E"9#nf!'!"!H"7#ng!&!"!I">#nh!%!"!J"?#ni!%!"!J"?
#nj!$!"!K"7#nk!$!"!K"<#nl!%!"!J"<#nm!%!"!J">#nn!$!"!K"6#no!$!"!K";#np!&!"!I"=#nq!&!"!I";#nr!'!"!H"4#ns!(!"!G"6#nt!%!"!J"3#nu!'!"!H"0
#nv!(!"!G"+#nw!'!"!H".#nx!$!"!K"4#ny!%!"!J"1#nz!)!"!F",#o!!!!"!N"6#o"!!!"!N"7#o#!!!"!N"8#o;!!!"!N"W#o<!!!"!M"S#o=!!!"!N"G#oA!!!"!M"5
#oB!!!"!K"A#oY!!!"!N"U#oZ!!!"!N"V#o^!!!"!N"T#o_!!!"!M"W#o`!!!"!M"%#ob!!!"!G"'#oc!!!"!N"2#od!!!"!N"-#ou!!!"!N"9#ov!!!"!N"?#ow!!!"!N"^
#ox!!!"!N"s#oy!!!"!N"j#oz!!!"!N"_#o{!!!"!N"a#o|!!!"!L"I#p$!!!"!G"$#p%!!!"!H"$#p&!!!"!I"*#p'!!!"!I"+#p(!!!"!J",#p)!!!"!J"&#p*!!!"!I",
#p+!!!"!I"-#p,!!!"!J"/#p-!!!"!I"(#p.!!!"!H".#p/!!!"!H"0#p0!!!"!G"1#p1!!!"!F"/#p2!!!"!I"4#p3!!!"!G"8#p4!!!$!F"-#p5!!!"!G":#p6!!!>!J"%
#p7!!!"!I"*#p8!!!"!E"0#p9!!!"!<"3#ra!0!"!?"u#rb!.!"!A#+#rc!-!"!B"v#rd!-!"!B"o#re!*!"!E%)#rf!-!"!B"m#rg!-!"!B"n#rh!-!"!B"_#ri!.!"!>"U
#rl!#!"!="*#rm!!!"!H#p#rn!!!"!N$"#ro!!!"!N$##rp!!!"!N%.#rq!!!"!N$$#rr!!!"!I#{#rs!!!%!@#a#rt!!!"!4"d#rw!!!"!>#2#rx!!!"!=#?#ry!!!"!9#*
#r}!0!"!?#'#r~!0!"!?"}#s!!0!"!?"{#s"!,!"!C&7#s#!0!"!?"y#s$!0!"!?"z#s%!0!"!?"o#s)!!!"!G#;#s*!!!"!N$G#s+!!!"!N$H#s,!!!"!N$H#s-!!!"!N%j
#s.!!!"!N$J#s/!!!"!N$H#s0!!!"!G$8#s1!!!"!?#&#s3!!!"!@#@#s4!!!"!D#h#s5!!!"!D#n#s6!!!"!@#Z#s7!!!$!9#7#s9!.!"!>#!#s:!-!"!B#&#s;!-!"!A"n
#s<!-!"!B"n#s=!*!"!E%C#s>!-!"!B"n#s?!-!"!A"m#s@!.!"!A"W#sA!1!"!>"U#sC!!!"!N%K#sD!!!$!4"(#sE!!!"!?#m#sF!!!#!H#n#sG!!!"!N#g#sH!!!"!N$q
#sI!!!"!N#b#sJ!!!#!N#b#sK!!!"!I#O#sL!#!"!>"_#sM!!!"!B%7#sO!!!"!9#1#sP!!!#!>#?#sQ!!!"!=#+#sU!0!"!?#&#sV!0!"!?"~#sW!0!"!?"~#sX!,!"!C&K
#sY!0!"!?"~#sZ!0!"!?"}#s^!0!"!?"o#sb!!!"!>#C#sc!!!"!G$6#sd!!!"!N$-#se!!!"!N$'#sf!!!"!N%F#sg!!!"!N$##sh!!!"!N$&#si!!!"!N#{#sj!!!"!G#$
#sl!!!'!9#;#sm!!!"!@#i#sn!!!"!D#n#so!!!"!D#Z#sp!!!"!@#;#sr!#!"!>"W#ss!!!"!A"`#st!!!"!A"n#su!!!"!A"m#sv!!!"!D%)#sw!!!"!A"o#sx!!!"!A"t
#sy!!!"!@#(#sz!!!"!="s#s}!:!"!5""#s~!/!"!@#W#t!!&!"!I#z#t"!!!"!N$$#t#!!!"!N%.#t$!!!"!N$"#t%!!!"!N$##t&!%!"!J#y#t'!.!"!>"o#t*!5!"!:#)
#t+!1!"!>#>#t,!1!"!>#6#t0!!!"!>"o#t1!!!#!>"z#t2!!!"!>"y#t3!!!"!B&6#t4!!!#!>"z#t5!!!"!>"|#t6!!!#!>#&#t:!0!"!?#&#t;!'!"!H$9#t<!!!"!N$H
#t=!!!"!N$J#t>!!!"!N%j#t?!!!"!N$I#t@!!!"!N$G#tA!!!"!N$F#tB!'!"!G#;#tD!5!"!:#6#tE!.!"!A#Y#tF!*!"!E#n#tG!*!"!E#k#tH!.!"!A#B#tJ!!!"!>"U
#tK!!!"!@"W#tL!!!"!A"m#tM!!!"!A"n#tN!!!"!D%C#tO!!!"!A"n#tP!!!"!A"m#tQ!!!"!A#!#tR!#!"!>"~#tT!!!"!I#9#tV!&!"!I#H#tW!!!"!N#a#tX!!!"!N#e
#tY!!!"!N$r#tZ!!!"!N#i#t^!%!"!I#l#t_!.!"!A#o#t`!:!"!5"r#tc!0!"!?#*#td!1!"!>#?#te!5!"!:#4#ti!!!"!>"o#tj!!!"!>"}#tk!!!"!>"~#tl!!!"!B&J
#tm!!!"!>"~#tn!!!"!>"~#to!!!"!>#$#ts!'!"!G#!#tt!!!"!N#|#tu!!!"!N$'#tv!!!"!N$$#tw!!!"!N%F#tx!!!"!N$&#ty!!!"!N$,#tz!'!"!H$6#t{!/!"!?#H
#t}!.!"!A#7#t~!*!"!E#X#u!!*!"!E#m#u"!.!"!A#h#u#!5!"!:#B#u*!!!"!N"H#uC!!!"!N"o#uD!!!"!N"o#uE!!!"!N"a#uF!!!"!N">#uL!!!"!N"4#uM!!!"!N"K
#uh!!!"!N"p#ui!!!"!N"W#uj!!!"!N"a#uk!!!"!N"<#un!!!"!?"0#uo!!!"!M"b#v(!!!"!N"P#v)!!!"!N"n#v*!!!"!N"X#v+!!!"!N"w#v,!!!"!N">#v.!!!"!5"#
#v/!!!"!F"@#v0!!!"!N"?#vA!!!"!N",#vB!!!"!N";#vC!!!"!N"c#vD!!!"!N"h#vE!!!"!N"v#vF!!!"!N"e#vG!!!"!N"a#vH!!!"!N"^#vM!!!"!A"+#vN!!!"!D")
#vO!!!"!G"'#vP!!!"!H".#vQ!!!"!I"-#vR!!!"!I"*#vS!!!"!J"(#vT!!!"!J".#vU!!!"!I"/#vV!!!"!I",#vW!!!"!J"$#vX!!!"!J"/#vY!!!"!H"0#vZ!!!"!H"-
#v^!!!"!G"-#v_!!!"!F"6#v`!!!#!I"7#va!!!"!G"6#vb!!!"!F"4#vc!!!"!G"1#vd!!!"!J"1#ve!!!"!I"2#vf!!!"!E"1#vg!#!"!:"$#vl!!!"!N"<#vm!!!"!N"Y
#w'!!!"!N"o#w(!!!"!N"X#w)!!!"!N"b#w*!!!"!N"8#w.!!!"!N"I#wE!!!"!N"i#wF!!!"!N"l#wG!!!"!N"Y#wH!!!"!N"l#wI!!!"!N"6#wK!'!"!G"%#wL!!!"!N"I
#wM!!!"!N"P#w_!!!"!N"##wb!!!"!N"I#wc!!!"!N"o#wd!!!"!N"k#we!!!"!N"h#wf!!!"!N"h#wg!!!"!N"r#wh!!!"!N"r#wi!,!"!C".#wm!*!"!E"0#wn!'!"!H"8
#wo!&!"!I"3#wp!%!"!J"2#wq!%!"!J"@#wr!$!"!K";#ws!$!"!K"7#wt!%!"!J"?#wu!%!"!J">#wv!$!"!K";#ww!%!"!J"7#wx!&!"!I"@#wy!&!"!I"@#wz!)!"!F";
#w{!(!"!G"4#w|!%!"!J"<#w}!'!"!H";#w~!(!"!G"3#x!!'!"!H"T#x"!$!"!K"<#x#!%!"!J"<#x$!)!"!F"9#x%!2!"!="8#x&!:!"!5"&#x(!!!"!D"7#x)!!!"!L"1
#x*!!!"!N"3#x+!!!"!N"7#x,!!!"!N";#x-!!!"!N";#xF!!!"!N"e#xG!!!"!N"V#xH!!!"!N"G#xN!!!"!N"6#xO!!!"!I"6#xP!!!"!N"9#xk!!!"!N"X#xl!!!"!N"T
#xm!!!"!N"G#xq!!!"!N"6#xr!!!"!N"C#y+!!!"!M"V#y,!!!"!N"W#y-!!!"!N"T#y.!!!"!N"X#y/!"!"!M"&#y1!'!"!G"(#y2!!!"!N"3#y3!!!"!N"&#yD!!!"!M":
#yE!!!"!N"@#yF!!!"!M"Z#yG!!!"!M"q#yH!!!"!N"k#yI!!!"!N"`#yJ!!!"!N"T#yK!"!"!M"J#yQ!'!"!H"&#yR!&!"!I"%#yS!%!"!J"+#yT!%!"!J",#yU!$!"!K"-
#yV!$!"!K"'#yW!%!"!J".#yX!%!"!J".#yY!$!"!K"0#yZ!$!"!K")#y^!&!"!I"!#y_!&!"!I"1#y`!'!"!H"2#ya!(!"!G"0#yb!%!"!J"5#yc!'!"!H"9#yd!(!"!G"1
#ye!'!"!H"&#yf!$!"!K"%#yg!%!"!J"+#yh!)!"!F"1#yi!2!"!="3#yn!!!"!K".#yo!!!"!N"?#yp!!!"!N"U#z*!!!"!N"W#z+!!!"!N"U#z,!!!"!N"G#z0!!!"!?"0
#z1!!!"!M"c#zH!!!"!N"b#zI!!!"!N"S#zJ!!!"!N"V#zK!!!"!N"F#zN!!!"!5"*#zO!!!"!F"R#zP!!!"!N"S#zd!!!"!N":#ze!!!"!N"6#zf!!!"!N"b#zg!!!"!N"a
#zh!!!"!N"^#zi!!!"!N"c#zj!!!"!N"j#zk!!!"!N"Y#zp!!!"!A"-#zq!!!"!D"9#zr!!!"!G"8#zs!!!"!H"3#zt!!!"!I"2#zu!!!"!I"@#zv!!!"!J"8#zw!!!"!J"=
#zx!!!"!I"=#zy!!!"!I"?#zz!!!"!J"7#z{!!!"!I"<#z|!!!"!H">#z}!!!"!H"<#z~!!!"!E"5#{!!!!"!F"8#{"!!!"!I"6#{#!!!"!G"1#{$!!!"!F"G#{%!!!"!G"S
#{&!!!"!J"5#{'!!!"!I"2#{(!!!"!E",#{0!!!"!N"H#{I!!!"!N"o#{J!!!"!N"o#{K!!!"!N"a#{L!!!"!N">#{R!!!"!N"<#{S!!!"!N"Z#{n!!!"!N"o#{o!!!"!N"X
#{p!!!"!N"b#{q!!!"!N"9#{u!!!"!N"H#|.!!!"!N"g#|/!!!"!N"l#|0!!!"!N"Z#|1!!!"!N"k#|2!!!"!N"5#|4!!!"!G"&#|5!!!"!N"B#|6!!!"!N"P#|H!!!"!N"L
#|I!!!"!N"o#|J!!!"!N"k#|K!!!"!N"h#|L!!!"!N"S#|M!!!"!N"r#|N!!!"!L"p#|O!!!"!B".#|S!!!"!D"0#|T!!!"!G"8#|U!!!"!I"7#|V!!!"!I"@#|W!!!"!I"@
#|X!!!"!J";#|Y!!!"!J"7#|Z!!!"!I"?#|^!!!"!I"?#|_!!!"!J":#|`!!!"!I"1#|a!!!"!H"?#|b!!!"!H"@#|c!!!"!G":#|d!!!"!F"5#|e!!!"!I"?#|f!!!"!G"8
#|g!!!"!F"1#|h!!!"!G".#|i!!!"!J"5#|j!!!"!I";#|k!!!"!E":#|l!!!"!<"8#|m!!!"!4"%#|r!!!"!N"5#|s!!!"!N"J#}-!!!"!N"o#}.!!!"!N"X#}/!!!"!N"a
#}0!!!"!N"<#}3!/!"!@"1#}4!!!"!N"b#}K!!!"!N"O#}L!!!"!N"o#}M!!!"!N"X#}N!!!"!N"w#}O!!!"!N"?#}Q!8!"!6"%#}R!(!"!G"L#}S!!!"!N"@#}g!!!"!N",
#}h!!!"!M";#}i!!!"!N"f#}j!!!"!N"i#}k!!!"!N"u#}l!!!"!N"s#}m!!!"!N"a#}n!!!"!N"a#}s!-!"!B"+#}t!*!"!E"*#}u!'!"!H"$#}w!%!"!J".#}x!%!"!J"*
#}y!$!"!K"(#}z!$!"!K"/#}{!%!"!J"/#}|!%!"!J"+#}}!$!"!K")#}~!%!"!J".#~!!&!"!I"/#~"!&!"!I".#~#!)!"!F",#~$!(!"!G"6#~%!%!"!J"8#~&!'!"!H"6
#~'!(!"!G"R#~(!'!"!H"0#~)!$!"!K"2#~*!%!"!J"2#~+!)!"!F"2#~,!2!"!:"%#~.!(!"!E"7#~/!!!"!N"/#~0!!!"!N"1#~1!!!"!N"5#~2!!!"!N":#~3!!!"!N";
#~L!!!"!N"e#~M!!!"!N"V#~N!!!"!N"G#~T!#!"!L".#~U!!!"!N"?#~V!!!"!L"R#~q!!!"!N"W#~r!!!"!N"U#~s!!!"!N"G#~w!/!"!@"0#~x!!!"!N"c$!1!!!"!N"b
$!2!!!"!N"S$!3!!!"!N"V$!4!!!"!N"F$!7!8!"!7"*$!8!(!"!G"R$!9!!!"!N"D$!J!!!"!N":$!K!!!"!M"6$!L!!!"!M"b$!M!!!"!N"a$!N!!!"!N"^$!O!!!"!N"c
$!P!!!"!N"h$!Q!!!"!N"Y$!V!-!"!B"-$!W!*!"!E":$!X!'!"!H"8$!Y!%!"!J"?$!Z!%!"!J"@$!^!%!"!J"@$!_!$!"!K"8$!`!$!"!K"=$!a!%!"!J"=$!b!%!"!J"?
$!c!$!"!K"7$!d!$!"!K"+$!e!&!"!I">$!f!&!"!I"<$!g!'!"!H"5$!h!(!"!G"8$!i!%!"!J"6$!j!'!"!H"1$!k!(!"!G",$!l!'!"!H"/$!m!$!"!K"5$!n!%!"!J"2
$!o!)!"!F",$!t!!!"!N"6$!u!!!"!N"8$!v!!!"!N"9$"0!!!"!N"X$"1!!!"!N"T$"2!!!"!N"G$"6!!!"!M"6$"7!!!"!L"B$"N!!!"!N"V$"O!!!"!N"W$"P!!!"!N"U
$"Q!!!"!N"X$"R!!!"!L"&$"T!!!"!G"($"U!!!"!N"3$"V!!!"!N"/$"j!!!"!N";$"k!!!"!N"@$"l!!!"!N"_$"m!!!"!N"t$"n!!!"!N"k$"o!!!"!N"`$"p!!!"!N"a
$"q!!!"!L"J$"w!!!"!G"%$"x!!!"!H"%$"y!!!"!I""$"z!!!"!I"!$"{!!!"!J"-$"|!!!"!J"'$"}!!!"!I"-$"~!!!"!I".$#!!!!"!J"0$#"!!!"!I")$##!!!"!H"/
$#$!!!"!H"1$#%!!!"!E"2$#&!!!"!F"0$#'!!!"!I"5$#(!!!"!G"9$#)!!!%!F".$#*!!!"!G"<$#+!!!?!J"%$#,!!!"!I"+$#-!!!"!E"1$#.!!!"!<"3$%S!0!"!?"u
$%T!.!"!A#*$%U!-!"!B"u$%V!-!"!B"p$%W!*!"!E%)$%X!-!"!B"m$%Y!-!"!B"n$%Z!-!"!B"^$%^!.!"!>"V$%a!#!"!="*$%b!!!"!H#p$%c!!!"!N$"$%d!!!"!N$#
$%e!!!"!N%.$%f!!!"!N$$$%g!!!"!I#{$%h!!!%!@#a$%i!!!"!4"d$%l!!!"!>#3$%m!!!"!=#?$%n!!!"!9#*$%r!0!"!?#'$%s!0!"!?"~$%t!0!"!?"{$%u!,!"!C&7
$%v!0!"!?"z$%w!0!"!?"z$%x!0!"!?"o$%|!!!"!G#;$%}!!!"!N$G$%~!!!"!N$H$&!!!!"!N$I$&"!!!"!N%j$&#!!!"!N$J$&$!!!"!N$H$&%!!!"!G$8$&&!!!"!?#&
$&(!!!"!@#@$&)!!!"!D#h$&*!!!"!D#n$&+!!!"!@#Z$&,!!!#!9#8$&.!.!"!>#!$&/!-!"!B#&$&0!-!"!B"q$&1!-!"!B"o$&2!*!"!E%C$&3!-!"!B"n$&4!-!"!A"m
$&5!.!"!A"V$&6!1!"!>"V$&9!!!"!4"($&:!!!"!?#l$&;!!!#!H#n$&<!!!"!N#g$&=!!!"!N$q$&>!!!"!N#b$&?!!!"!N#c$&@!!!"!I#O$&A!#!"!>"_$&D!!!$!9#1
$&E!!!"!>#@$&F!!!"!=#+$&J!0!"!?#&$&K!0!"!?"}$&L!0!"!?"~$&M!,!"!C&J$&N!0!"!?"~$&O!0!"!?"}$&P!0!"!?"o$&T!!!"!>#C$&U!!!"!G$6$&V!!!"!N$-
$&W!!!"!N$($&X!!!"!N%G$&Y!!!"!N$#$&Z!!!"!N$&$&^!!!"!N#|$&_!!!"!G#$$&a!!!&!9#<$&b!!!"!@#i$&c!!!"!D#n$&d!!!"!D#Z$&e!!!"!@#;$&g!#!"!>"W
$&h!!!"!A"`$&i!!!"!A"n$&j!!!"!A"l$&k!!!"!D%($&l!!!"!A"p$&m!!!"!A"t$&n!!!"!@#)$&o!!!"!="s$&r!:!"!5""$&s!/!"!@#U$&t!&!"!I#z$&u!!!"!N$$
$&v!!!"!N%.$&w!!!"!N$"$&x!!!"!N$#$&y!%!"!J#y$&z!.!"!>"o$&}!5!"!:#)$&~!0!"!?#>$'!!1!"!>#6$'%!!!"!>"o$'&!!!#!>"z$''!!!#!>"y$'(!!!"!B&6
$')!!!#!>"z$'*!!!#!>"}$'+!!!#!>#&$'/!0!"!?#&$'0!'!"!H$9$'1!!!"!N$H$'2!!!"!N$J$'3!!!"!N%j$'4!!!"!N$I$'5!!!"!N$G$'6!!!"!N$F$'7!'!"!G#;
$'9!5!"!:#6$':!.!"!A#Y$';!*!"!E#n$'<!*!"!E#k$'=!.!"!A#B$'?!!!"!>"U$'@!!!"!@"W$'A!!!"!A"m$'B!!!"!A"n$'C!!!"!D%C$'D!!!"!A"o$'E!!!"!A"m
$'F!!!"!A#!$'G!#!"!>"~$'K!&!"!I#H$'L!!!"!N#a$'M!!!"!N#e$'N!!!"!N$q$'O!!!"!N#i$'P!%!"!I#m$'Q!.!"!A#p$'R!:!"!5"r$'U!0!"!?#*$'V!1!"!>#?
$'W!5!"!:#5$'^!!!"!>"p$'_!!!"!>"}$'`!!!"!>"~$'a!!!"!B&J$'b!!!"!>"~$'c!!!"!>"}$'d!!!"!>#$$'h!'!"!G#!$'i!!!"!N#}$'j!!!"!N$'$'k!!!"!N$$
$'l!!!"!N%F$'m!!!"!N$'$'n!!!"!N$,$'o!'!"!H$6$'p!/!"!?#H$'r!.!"!A#7$'s!*!"!E#X$'t!*!"!E#n$'u!.!"!A#h$'v!5!"!:#B$)H!'!!!K"!$)I!"!!!K"!
$)`!!!#!Q"/$)a!"!!!K"/$)b!!!#!Q"/$)c!"!!!K"/$)f!$!#!G"0$+3!:!!"!"$$+x!!!,!K"{$+y!#!,!K"{$+z!!!,!J"{$+{!$!,!J"{$+|!!!#!K"3$+}!#!#!K"3
$+~!!!#!K"3$,!!#!#!K"3$,&!.!$!?"&$,'!"!$!?"&$,*!!!,!K"{$,+!#!,!K"{$,>!!!"!Y"2$,?!!!"!Y"'$,@!!!"!Y"2$,A!!!"!Y"'$-s!*!1!<":$-t!)!1!<":
$Yc!(!"!G":$Yg!!!"!N"'$Yi!,!"!C"4$Ym!!!"!M"%$Yp!!!"!N".$Yq!!!"!L"&$Yr!!!"!N"$$Yu!!!"!N"8$Y|!"!"!M";$Z%!!!"!N"($Z(!!!"!N""$Z,!!!"!N""
$Z-!2!"!="!$Z1!!!"!B""$Z4!0!"!?"!$Z8!!!"!E"%$ZF!!!"!F"*$ZM!!!"!E"*$ZT!!!"!C")$Zl!!!"!:"3$Zo!2!"!="-$Zq!!!"!M")$Zs!!!"!="($Zv!4!"!9"&
$Zx!!!"!K">$Z|!!!"!N"/$^!!!!"!M":$^"!!!"!N""$^$!!!"!N"%$^%!$!"!K"B$^'!!!"!N"#$^(!!!"!K"%$^,!!!"!N":$^.!!!"!N">$^/!!!"!<"A$^0!!!"!F"{
$^1!!!"!F#%$^2!)!"!A"T$^3!!!"!F#3$^>!$!"!K"p$^?!!!"!9"7$^@!!!"!9"N$^A!!!"!<##$^B!!!"!@#B$^C!!!"!D#2$^D!!!"!B"f$^H!!!"!="O$^I!!!"!@"j
$^J!!!"!D#)$^K!!!"!B#=$^L!!!"!C"b$^P!!!"!N#b$^Q!!!"!N"v$^R!!!"!N#3$^S!!!"!N#0$^U!1!"!>"M$^W!!!"!N"|$^X!!!"!N"}$^Y!!!"!N#*$^Z!!!"!N"}
$^^!#!"!L"^$^`!!!"!N"S$^a!!!"!N"d$^b!%!"!J"k$^c!.!"!A"Q$^d!<!"!3"'$^e!!!"!N"l$^f!!!"!N"l$^g!$!"!K"Z$^h!.!"!<"($b2!(!"!G"0$b5!,!"!C"5
$b6!!!"!N"B$b8!!!"!N"<$b9!1!"!>"'$b:!!!$!N"*$b;!,!"!B"($b=!!!"!F")$b>!7!"!("8$b?!!!"!L"8$b@!!!"!N"'$bA!!!"!N""$bD!!!"!L"7$bG!"!"!M"(
$bK!!!"!N"2$bN!!!"!N"*$bP!4!"!;"($bR!!!"!N".$bS!!!"!<")$ba!0!"!?"&$bh!,!"!C"($bo!)!"!F")$b}!(!"!G")$c&!)!"!F"($c-!+!"!D"#$c;!2!"!="-
$c>!!!"!:".$c@!!!"!N"5$cB!4!"!:")$cD!!!"!M"2$cE!!!#!="($cG!!!"!N"4$cH!!!"!N"($cJ!!!"!N"($cK!!!"!K"?$cM!!!"!N"%$cR!!!"!M"+$cY!!!"!K".
$c^!!!"!N"1$c_!)!"!>"'$c`!!!"!F"i$ca!!!"!F"_$cb!!!"!8"4$cc!!!"!I"q$cn!!!"!N"f$co!!!"!9",$cp!!!"!="J$cq!!!"!@"r$cr!!!"!D#-$cs!!!"!B"|
$ct!!!"!C"W$cx!!!"!9"O$cy!!!"!="b$cz!!!"!@#($c{!!!"!D#+$c|!!!"!B"k$d"!!!"!N#J$d#!!!"!N#)$d$!!!"!N#+$d%!!!"!N#!$d'!#!"!L"I$d)!!!"!M#)
$d*!!!"!N#,$d+!!!"!N#)$d,!$!"!K"{$d-!1!"!>"^$d/!!!"!M"$$d0!!!"!N"U$d1!!!"!N"i$d2!$!"!K"P$d3!.!"!<"'$d4!!!"!M"i$d5!%!"!J"k$d6!.!"!A"^
$d7!<!"!3")$d<!!!"!="-$d?!2!"!="-$dB!!!"!O".$dE!!!"!=".$dF!2!"!=".$dH!!!"!="-$dI!!!"!N"-$dJ!2!"!="-$dY!2!"!=".$dZ!!!"!=".$gb!!!"!F"0
$ge!!!"!N"<$gf!!!"!L"A$gh!!!"!B"5$gi!(!"!G")$gj!!!"!N"8$gk!0!"!("8$gm!!!"!="'$gn!!!"!B"($go!!!"!N",$gp!"!"!M"7$gt!!!"!M"'$gv!!!"!N"!
$gw!!!"!N"2$g{!!!"!L"($g~!!!"!N".$h"!1!"!>")$h$!!!"!N"*$h%!!!"!:"($h+!!!"!N"!$h3!!!"!>"&$h:!!!"!B"($hA!!!"!E")$hO!!!"!F")$hV!!!"!E"(
$h`!!!"!C"#$hk!4!"!;".$hn!!!"!<"-$hp!!!"!N"1$hr!1!"!>"*$ht!!!"!N"5$hu!"!"!9")$hw!#!"!L"?$hx!!!"!N"%$hz!!!"!N"($h{!!!"!M"4$h}!!!"!N"'
$h~!!!"!N"+$i+!!!"!M"'$i.!2!"!="%$i/!(!"!G"l$i0!(!"!G"V$i1!%!"!A"@$i2!(!"!G"l$i=!!!"!J"{$i>!5!"!9",$i?!5!"!:"P$i@!1!"!>"b$iA!.!"!A#(
$iB!*!"!E#+$iC!,!"!C"k$iG!1!"!>"J$iH!.!"!A"s$iI!*!"!E#-$iJ!,!"!C"|$iK!+!"!D"W$iO!!!"!M#J$iP!!!"!N#)$iQ!!!"!N#,$iR!!!"!N#)$iT!!!#!="Z
$iV!!!"!M#)$iW!!!"!N#+$iX!!!"!N#!$iY!!!"!N"f$iZ!!!"!K"I$i_!!!"!N"$$i`!!!"!N"i$ia!!!"!I"k$ib!!!#!@"Z$ic!!!"!2")$id!!!#!N"S$ie!!!$!N"g
$if!!!"!J"P$ig!%!"!<"'$m1!!!"!G":$m4!!!"!B"4$m5!!!"!N"'$m9!!!"!N".$m;!!!"!N"%$m?!!!"!M"8$mC!"!"!M"&$mE!!!"!N"$$mF!!!"!L":$mM!!!"!N"(
$mT!!!"!N"!$mV!!!"!="!$mX!!!"!N""$m`!!!"!>"!$mc!,!"!C""$mj!)!"!F"%$mx!(!"!G"*$n!!)!"!F"*$n(!+!"!D")$n:!!!"!<"-$n=!4!"!;"3$nA!!!"!:"&
$nC!!!"!N"+$nD!1!"!>"($nF!!!"!M"/$nJ!#!"!L"=$nM!!!"!J"B$nN!!!"!N"$$nP!!!"!N"%$nQ!!!"!N":$nS!!!"!N""$nT!!!"!M"&$nX!#!"!L"6$nZ!!!"!N"%
$n^!(!"!>";$n_!(!"!G"z$n`!(!"!G"{$na!6!"!9"d$nb!%!"!J"|$nm!!!"!N"}$nn!5!"!:"6$no!1!"!>"O$np!.!"!A"j$nq!*!"!E#)$nr!,!"!C#=$ns!+!"!D"b
$nw!5!"!:"N$nx!2!"!=##$ny!.!"!A#B$nz!*!"!E#2$n{!,!"!C"f$o!!!!"!N#b$o"!!!"!N"|$o#!!!"!N"}$o$!!!"!N#*$o&!!!"!K"^$o(!!!"!N"v$o)!!!"!N#3
$o*!!!"!N#0$o+!!!"!J"p$o,!!!"!="M$o.!!!"!N"S$o/!!!"!N"l$o0!!!"!N"l$o1!!!"!J"Z$o2!%!"!<"($o3!!!"!N"d$o4!!!"!I"k$o5!!!"!@"Q$o6!!!"!2"'
$oC!(!"!G":$oG!!!"!N"%$oI!,!"!C"4$oM!!!"!L"%$oP!!!"!N".$oQ!!!"!L"%$oR!!!"!N"$$oT!!!"!N"$$oU!!!"!N"8$oW!!!"!N"$$o_!"!"!M"<$oa!!!"!N"$
$oc!!!"!N"$$oe!!!"!N"$$of!!!"!N"0$oh!!!"!N"$$oi!!!"!N""$oj!!!"!N"$$ol!!!"!N"$$om!!!"!N"1$on!2!"!="!$oo!!!"!N"$$op!!!"!N"$$oq!!!"!N"$
$os!!!"!N"$$ot!!!"!N"1$ou!0!"!?"!$ov!!!"!N"$$ow!!!"!N"$$ox!!!"!N"$$oy!!!"!E"%$oz!!!"!N"$$o{!!!"!N"&$o|!,!"!C"!$o}!!!"!N"$$o~!!!"!N"$
$p!!!!"!N"$$p#!!!"!N"$$p$!!!"!N"&$p&!!!"!N"$$p'!!!"!N"$$p(!!!"!N"$$p)!!!"!F"*$p*!!!"!N"$$p+!!!"!N"$$p-!!!"!N"&$p.!!!"!N"$$p/!!!"!N"$
$p0!!!"!E"*$p1!!!"!N"$$p2!!!"!N"&$p4!!!"!N"$$p5!!!"!N"$$p6!!!"!N"$$p7!!!"!C")$p8!!!"!N"$$p9!!!"!N"0$p;!!!"!N"$$p<!!!"!N"&$p=!!!"!N"$
$p?!!!"!N"$$p@!!!"!N"($pB!!!"!N"&$pD!!!"!N"$$pF!!!"!N"$$pG!!!"!N";$pI!!!"!N"$$pJ!!!"!N"2$pK!!!"!N"$$pL!!!"!:"3$pM!!!"!N"$$pN!!!"!N"D
$pO!2!"!="/$pP!!!"!N"$$pQ!!!"!M"4$pR!!!"!N"'$pS!!!"!="($pT!!!"!N"'$pU!!!"!N"@$pW!!!"!N"$$pX!!!"!K">$p_!!!"!N"/$pb!!!"!M"9$pc!!!"!N""
$pe!!!"!N"%$pf!$!"!K"B$ph!!!"!N"#$pi!!!"!K"%$pm!!!"!N":$po!!!"!N">$pp!!!"!<"@$pq!!!"!F"y$pr!!!"!F#$$ps!)!"!A"S$pt!!!"!F#3$pu!!!"!9#-
$pv!!!"!9"J$pw!!!"!<"{$px!!!"!@#;$py!!!"!D#,$pz!!!"!B"a$p~!!!"!<"I$q!!!!"!@"c$q"!!!"!C"w$q#!!!"!B#'$q$!!!"!C"X$q(!!!"!N#a$q)!!!"!N"q
$q*!!!"!N#+$q+!!!"!N#*$q,!#!"!L"f$q-!1!"!>"I$q/!!!"!N"u$q0!!!"!N"u$q1!!!"!N"y$q2!!!"!N"p$q3!#!"!L"@$q5!!!"!N"P$q6!!!"!N"a$q7!$!"!K"f
$q8!.!"!A"K$q9!<!"!3"$$q:!!!"!N"f$q;!!!"!N"b$q<!%!"!J"U$qS!!!"!I"q$qV!(!"!G"/$qY!,!"!C"5$qZ!!!"!N"B$q_!!!"!N"<$q`!1!"!>"'$qa!!!"!N"*
$qb!,!"!B"($qc!!!"!M"$$qd!!!"!F")$qe!7!"!("6$qf!!!"!K"C$qg!!!"!N"&$qh!!!"!N"%$qj!!!"!N"$$qk!!!"!L"/$qm!!!"!N"$$qn!"!"!M"'$qo!!!"!N"$
$qq!!!"!N"$$qr!!!"!L":$qt!!!"!N"$$qy!!!"!N"=$qz!!!"!<")$q{!!!"!N"$$q|!!!"!N"#$q}!!!"!N"$$r!!!!"!N"$$r"!!!"!N"'$r$!!!"!N"$$r%!!!"!N"$
$r&!!!"!N"$$r'!0!"!?"&$r(!!!"!N"$$r)!!!"!N"1$r+!!!"!N"$$r,!!!"!N"$$r-!!!"!N"$$r/!!!"!N"$$r0!!!"!N"1$r2!!!"!N"$$r3!!!"!N"$$r4!!!"!N"$
$r5!)!"!F")$r6!!!"!N"$$r7!!!"!N")$r9!!!"!N"$$r:!!!"!N"$$r;!!!"!N"$$r=!!!"!N"$$r>!!!"!N"$$r@!!!"!N"$$rA!!!"!N"$$rB!!!"!N"$$rC!(!"!G")
$rD!!!"!N"$$rE!!!"!N"/$rG!!!"!N"&$rH!!!"!N"$$rI!!!"!N"$$rJ!)!"!F"($rK!!!"!N"$$rL!!!"!N"%$rN!!!"!N"$$rO!!!"!N"$$rP!!!"!N"$$rQ!+!"!D"#
$rR!!!"!N"$$rS!!!"!N"0$rU!!!"!N"$$rV!!!"!N"($rW!!!"!N"$$rY!!!"!N"$$rZ!!!"!N"($r_!!!"!N"&$ra!!!"!N"$$rc!!!"!N"$$rd!!!"!N"@$re!!!"!:"/
$rf!!!"!N"$$rg!!!"!N"5$ri!4!"!:")$rj!!!"!N"#$rk!!!"!M"@$rl!!!$!="($rm!!!"!N"#$rn!!!"!N"4$ro!!!"!N"($rq!!!"!N"($rr!!!"!K"?$rt!!!"!N"%
$ry!!!"!M"+$s"!!!"!K".$s$!!!"!N"1$s%!)!"!>"'$s&!!!"!F"i$s'!!!"!F"a$s(!!!"!8"3$s)!!!"!9#"$s*!!!"!<"F$s+!!!"!@"m$s,!!!"!D#&$s-!!!"!B"u
$s.!!!"!C"S$s2!!!"!9"J$s3!!!"!<"^$s4!!!"!@"u$s5!!!"!C"w$s6!!!"!B"X$s:!"!"!M#G$s;!!!"!N#$$s<!!!"!N#$$s=!!!"!N"z$s>!!!"!N"a$s?!#!"!L"E
$sA!!!"!M#"$sB!!!"!N##$sC!!!"!N"{$sD!$!"!K"l$sE!1!"!>"G$sG!!!"!N""$sH!!!"!N"N$sI!!!"!N"a$sJ!$!"!K"K$sK!.!"!<"$$sL!!!"!L"b$sM!%!"!J"c
$sN!/!"!@"P$sj!!!"!F"/$sm!!!"!N"<$sn!!!"!L"A$sp!!!"!B"5$sq!(!"!G")$sr!!!"!N"C$ss!0!"!("8$st!!!"!N"$$su!!!"!="'$sv!!!"!B")$sw!!!"!N",
$sx!"!"!M"8$sy!!!"!N"$$s{!!!"!N"$$s|!!!"!N"$$s~!!!"!N"%$t!!!!"!N":$t"!!!"!N"$$t$!!!"!N"$$t%!!!"!L"($t'!!!"!N"$$t(!!!"!N"%$t,!!!"!N"*
$t-!!!"!:"($t/!!!"!N"'$t0!!!"!N"$$t2!!!"!N"$$t3!!!"!N"#$t5!!!"!N"$$t6!!!"!N"1$t7!!!"!N"$$t9!!!"!N"$$t:!!!"!N"$$t;!!!"!>"&$t<!!!"!N"$
$t=!!!"!N"$$t>!!!"!N"$$t@!!!"!N"$$tA!!!"!N"$$tB!!!"!B"($tC!!!"!N"$$tD!!!"!N"0$tE!!!"!N"$$tG!!!"!N"$$tH!!!"!N"$$tI!!!"!E")$tJ!!!"!N"$
$tK!!!"!N"$$tL!!!"!N"$$tN!!!"!N"$$tO!!!"!N"$$tQ!!!"!N"$$tR!!!"!N"1$tS!!!"!N"$$tU!!!"!N"$$tV!!!"!N"&$tW!!!"!F"'$tX!!!"!N"$$tY!!!"!N"1
$tZ!!!"!N"$$t_!!!"!N"$$t`!!!"!N"$$tb!!!"!N"$$tc!!!"!N"1$td!!!"!N"$$tf!!!"!N"$$tg!!!"!N"$$th!!!"!C""$ti!!!"!N"$$tj!!!"!N"($tk!!!"!N"&
$tm!!!"!N"$$tn!!!"!N")$tp!!!"!N"$$tq!!!"!N"0$tt!!!"!N"$$tu!!!"!N"0$tv!!!"!<",$tw!!!"!N"$$tx!!!"!N"@$ty!!!"!N"#$tz!1!"!>"*$t{!!!"!N"#
$t|!!!"!N"5$t}!"!"!9")$u!!#!"!L"?$u"!!!"!N"%$u$!!!"!N"($u%!!!"!M"4$u'!!!"!N"($u(!!!"!N"*$u3!!!"!M"&$u6!2!"!="%$u7!(!"!G"l$u8!(!"!G"X
$u9!%!"!A"?$u:!(!"!G"k$u;!5!"!9#!$u<!5!"!:"J$u=!2!"!="^$u>!.!"!A"~$u?!*!"!E#%$u@!,!"!C"a$uD!2!"!="F$uE!.!"!A"j$uF!+!"!D"x$uG!,!"!C"p
$uH!+!"!D"K$uL!!!"!L#G$uM!!!"!N#"$uN!!!"!N#'$uO!!!"!N##$uP!!!"!K"t$uQ!!!"!="V$uS!!!"!N"~$uT!!!"!N"{$uU!!!"!N"q$uV!!!"!N"V$uW!!!"!K"5
$uY!!!"!N""$uZ!!!"!N"c$u^!!!"!J"f$u_!!!"!@"U$u`!!!"!2"%$ua!!!"!N"K$ub!!!"!N"X$uc!!!"!I"B$u|!!!"!F":$v!!!!"!B"4$v"!!!"!N"%$v&!!!"!N".
$v(!!!"!N"%$v,!!!"!M"8$v-!!!"!N"$$v/!!!"!N"$$v0!"!"!M"&$v2!!!"!N"$$v3!!!"!L"6$v:!!!"!N"'$v;!!!"!N"$$v=!!!"!N"$$v@!!!"!N"$$vA!!!"!N"1
$vB!!!"!N"$$vC!!!"!="!$vD!!!"!N"$$vE!!!"!N""$vG!!!"!N"$$vH!!!"!N"$$vI!!!"!N"$$vK!!!"!N"$$vL!!!"!N"$$vM!,!"!C""$vN!!!"!N"$$vO!!!"!N"0
$vP!!!"!N"$$vR!!!"!N"$$vS!!!"!N"$$vT!)!"!F"%$vU!!!"!N"$$vV!!!"!N"&$vW!!!"!N"$$vY!!!"!N"$$vZ!!!"!N"$$v_!!!"!N"$$v`!!!"!N"1$va!!!"!N"$
$vc!!!"!N"$$vd!!!"!N"&$vf!!!"!N"$$vg!!!"!N"1$vh!!!"!N"$$vj!!!"!N"$$vk!!!"!N"$$vm!!!"!N"$$vn!!!"!N"1$vo!!!"!N"$$vq!!!"!N"$$vr!!!"!N"$
$vs!+!"!D"($vt!!!"!N"$$vu!!!"!N"($vv!!!"!N"$$vx!!!"!N"$$vy!!!"!N"&$v{!!!"!N"$$w!!!!"!N"$$w"!!!(!K"$$w$!!!"!N"$$w%!!!"!N"D$w&!!!"!N"$
$w'!!!"!<"1$w(!!!"!N"$$w)!!!"!N"4$w*!4!"!;"3$w+!!!"!N"$$w,!!!"!N"@$w-!!!"!N"$$w.!!!"!:"&$w/!!!"!N"'$w0!!!"!N"6$w1!1!"!>"($w2!!!"!N"'
$w3!!!"!M"/$w7!#!"!L"=$w:!!!"!J"B$w;!!!"!N"$$w=!!!"!N"%$w>!!!"!N":$w@!!!"!N""$wA!!!"!M"&$wC!6!"!9"d$wE!#!"!L"6$wF!(!"!G"{$wG!!!"!N"%
$wH!(!"!>";$wI!(!"!G"z$wJ!%!"!J"z$wM!5!"!:#+$wN!2!"!="I$wO!.!"!A"e$wP!*!"!E#"$wQ!,!"!C#7$wR!+!"!D"Z$wV!5!"!:"J$wW!2!"!="w$wX!.!"!A#,
$wY!+!"!D#'$wZ!,!"!C"U$wa!!!"!N#a$wb!!!"!N"j$wc!!!"!N"w$wd!!!"!N#$$we!!!"!N"o$wf!!!"!K"S$wh!!!"!N"n$wi!!!"!N##$wj!!!"!N#"$wk!!!"!J"b
$wl!!!"!="3$wn!!!"!N"P$wo!!!"!N"g$wp!!!"!N"f$wq!!!"!J"U$wr!%!"!<"$$ws!!!"!N"Z$wt!!!"!I"`$wu!!!"!?"B$x0!*!"!E",$x6!,!"!C"3$x:!!!"!L"%
$x=!!!"!N"0$x>!#!"!J"($x?!!!"!N"#$xA!!!"!N"$$xB!!!"!N"0$xD!!!"!N"$$xI!"!"!M"=$xK!!!"!N"$$xL!!!"!N"!$xM!!!"!N"$$xO!!!"!N"$$xP!!!"!N"0
$xR!!!"!N"$$xS!!!"!N"&$xT!!!"!N"$$xV!!!"!N"$$xW!!!"!N"0$xY!!!"!N"$$xZ!!!"!N"$$x^!!!"!N"$$x`!!!"!N"$$xa!!!"!N"$$xc!!!"!N"$$xd!!!"!N"$
$xe!!!"!N"$$xf!!!"!E"!$xg!!!"!N"$$xh!!!"!N"$$xj!!!"!N"$$xk!!!"!N"$$xl!!!"!N"$$xn!!!"!N"$$xo!!!"!N"&$xq!!!"!N"$$xr!!!"!N"$$xs!!!"!N"$
$xt!!!"!F"($xu!!!"!N"$$xv!!!"!N"$$xw!!!"!F"6$xx!!!"!N"&$xy!!!"!N"$$xz!!!"!N"$$x{!!!"!E"!$x|!!!"!N"$$x}!!!"!N"&$y!!!!"!N"$$y"!!!"!N"$
$y#!!!"!N"$$y$!!!"!C")$y%!!!"!N"$$y&!!!"!N"0$y(!!!"!N"$$y)!!!"!N"&$y*!!!"!N"$$y,!!!"!N"$$y-!!!"!N"($y/!!!"!N"&$y1!!!"!N"$$y3!!!"!N"$
$y4!!!"!N";$y6!!!"!N"$$y7!!!"!N"/$y8!!!"!N"$$y:!!!"!N"$$y;!!!"!N"D$y<!2!"!="0$y=!!!"!N"$$y>!!!"!M"5$y?!!!"!N"'$y@!!!"!="($yA!!!"!N"&
$yB!!!"!N"@$yC!4!"!9"&$yD!!!"!N"$$yE!!!"!K">$yI!!!"!N"/$yL!!!"!G":$yM!!!"!N""$yO!!!"!N"%$yP!$!"!K"$$yR!!!"!N"$$yS!!!"!K"%$yZ!!!"!;"A
$y^!!!"!F"b$y_!!!"!F"Y$yb!!!"!9"7$yc!!!"!9"N$yd!!!"!<##$ye!!!"!@#A$yf!!!"!D#2$yg!!!"!B"f$yk!!!"!="O$yl!!!"!E"l$ym!!!"!E#M$yn!!!"!F#W
$yo!!!"!D"y$ys!!!"!N#b$yt!.!"!A"f$yu!!!"!N#1$yv!!!"!N#0$yw!#!"!L"l$yx!2!"!<"N$yz!!!"!N"{$y{!!!"!N"x$y|!!!"!N"y$y}!!!"!N"r$y~!1!"!9"@
$z"!!!"!N"T$z#!!!"!N"Y$z$!$!"!K"l$z%!.!"!A"Q$z&!;!"!4"($z'!!!"!N"l$z(!!!"!N"h$z)!$!"!K"E$zB!*!"!E"#$zE!,!"!C"5$zF!!!"!N"8$zH!!!"!N"7
$zJ!!!#!N"*$zL!!!"!N"$$zM!!!"!C"($zN!7!"!("8$zO!!!"!K"B$zP!"!"!M"&$zQ!"!"!M"#$zS!!!"!N"$$zV!!!"!N"&$zW!"!"!M""$zX!!!"!N"$$zZ!!!"!N"$
$z^!!!"!M"4$z`!!!"!N"$$ze!!!"!N"=$zf!!!"!=")$zg!!!"!N"$$zh!!!"!N"#$zi!!!"!N"$$zk!!!"!N"$$zl!!!"!N"'$zn!!!"!N"$$zo!!!"!N"$$zp!!!"!N"$
$zq!0!"!?"%$zr!!!"!N"$$zs!!!"!N"0$zu!!!"!N"$$zv!!!"!N"$$zw!!!"!N"$$zy!!!"!N"$$zz!!!"!N"$$z|!!!"!N"$$z}!!!"!N"$$z~!!!"!N"$${!!)!"!F"$
${"!!!"!N"$${#!!!"!N"$${%!!!"!N"$${&!!!"!N"$${'!!!"!N"$${)!!!"!N"$${*!!!"!N"$${,!!!"!N"$${-!!!"!N"$${.!!!"!N"$${/!(!"!G"(${0!!!"!N"$
${1!!!"!N"/${3!!!"!N"&${4!!!"!N"$${5!!!"!N"$${6!)!"!F"!${7!!!"!N"$${8!!!"!N"%${:!!!"!N"$${;!!!"!N"$${<!!!"!N"$${=!+!"!D"#${>!!!"!N"$
${?!!!"!N"0${A!!!"!N"$${B!!!"!N"(${C!!!"!N"$${E!!!"!N"$${F!!!"!N"(${H!!!"!N"&${J!!!"!N"$${L!!!"!N"$${M!!!"!N"@${N!!!"!:".${O!!!"!N"$
${P!!!"!N"5${S!!!"!N"#${T!!!"!M"@${U!!!#!=")${V!!!"!N"#${W!!!"!N"4${X!!!"!N"(${Z!!!"!N"'${^!!!"!K"?${`!!!"!N"%${o!)!"!>"'${p!!!"!F"P
${q!!!"!F"@${t!!!"!9",${u!!!"!<"J${v!!!"!@"s${w!!!"!D#,${x!!!"!B"}${y!!!"!C"X${}!!!"!9"O${~!!!"!<"~$|!!!!"!E#V$|"!!!"!E#O$|#!!!"!F"~
$|'!!!"!N#K$|(!!!"!N"w$|)!!!"!N#+$|*!!!"!N#"$|+!!!"!N"f$|,!#!"!L"K$|.!!!"!N#)$|/!!!"!N#)$|0!!!"!N#"$|1!/!"!@"r$|2!<!"!3"G$|4!!!"!N"%
$|5!!!"!N"`$|6!!!"!N"h$|7!$!"!K"P$|8!-!"!>"'$|9!!!"!M"i$|:!%!"!J"f$|;!/!"!?"<$|T!!!"!D"%$|W!!!"!N"<$|X!!!"!L"<$|Z!!!"!B"'$|_!"!"!M"B
$|a!!!"!N"$$|b!!!"!="&$|c!!!"!B"($|d!!!"!N",$|e!"!"!K"7$|h!!!"!N"#$|k!!!"!N"%$|l!!!"!N"1$|m!!!"!N"$$|o!!!"!N"$$|p!!!"!L""$|r!!!"!N"$
$|s!!!"!N"%$|w!!!"!N")$|x!!!"!:"($|z!!!"!N"'$|{!!!"!N"$$|}!!!"!N"$$|~!!!"!N"#$}"!!!"!N"$$}#!!!"!N"1$}$!!!"!N"$$}&!!!"!N"$$}'!!!"!N"$
$}(!!!"!>"%$})!!!"!N"$$}*!!!"!N"$$}+!!!"!N"$$}-!!!"!N"$$}.!!!"!N"$$}0!!!"!N"$$}1!!!"!N",$}2!!!"!N"$$}4!!!"!N"$$}5!!!"!N"$$}6!!!"!E"(
$}7!!!"!N"$$}8!!!"!N"$$}9!!!"!N"$$};!!!"!N"$$}<!!!"!N"$$}>!!!"!N"$$}?!!!"!N"0$}@!!!"!N"$$}B!!!"!N"$$}C!!!"!N"&$}D!!!"!F"'$}E!!!"!N"$
$}F!!!"!N")$}G!!!"!N"$$}I!!!"!N"$$}J!!!"!N"$$}L!!!"!N"$$}M!!!"!N"1$}N!!!"!N"$$}P!!!"!N"$$}Q!!!"!N"$$}R!!!"!C""$}S!!!"!N"$$}T!!!"!N"(
$}U!!!"!N"&$}W!!!"!N"$$}X!!!"!N"($}Z!!!"!N"$$}^!!!"!N"-$}a!!!"!N"$$}b!!!"!N"/$}c!!!"!<"-$}d!!!"!N"$$}e!!!"!N"8$}f!!!"!N"#$}h!!!"!N"#
$}i!!!"!N"5$}j!"!"!9")$}l!#!"!L"?$}m!!!"!N"%$}o!!!"!N"($}p!!!"!M"4$}s!'!"!H"+$~#!3!"!<"%$~$!(!"!G"P$~%!(!"!G"5$~'!(!"!F".$~(!5!"!9",
$~)!5!"!:"P$~*!2!"!="b$~+!.!"!A#'$~,!*!"!E#+$~-!,!"!C"f$~1!1!"!>"J$~2!)!"!F"}$~3!)!"!F#H$~4!(!"!G#P$~5!*!"!E"~$~9!!!"!N#J$~:!!!"!N#-
$~;!!!"!N#0$~<!!!"!N#)$~=!!!"!K"{$~>!!!"!="^$~@!!!"!M#&$~A!!!"!N#$$~B!!!"!M"v$~C!!!"!N"Z$~D!%!"!9"9$~F!!!"!N"$$~G!!!"!N"n$~H!!!"!J"s
$~I!!!#!@"Z$~J!!!"!3")$~K!!!"!N"Q$~L!!!"!N"b$~M!!!"!J"<$~T!7!"!8""$~U!!!"!9"%$~i!!!"!D"2$~l!!!"!B"4$~m!!!"!N"#$~q!!!"!N"-$~s!!!"!N"%
$~w!!!"!L"/$~x!!!"!L"$$~z!!!"!N"$$~{!"!"!M"!$~}!!!"!N"$$~~!!!"!L",%!'!!!"!N"'%!(!!!"!N"$%!*!!!"!N"$%!-!!!"!N"$%!.!!!"!N"1%!/!!!"!N"$
%!0!!!"!="!%!1!!!"!N"$%!2!!!"!N""%!4!!!"!N"$%!5!!!"!N"$%!6!!!"!N"$%!8!!!"!N"$%!9!!!"!N"$%!;!!!"!N"$%!<!!!"!N",%!=!!!"!N"$%!?!!!"!N"$
%!@!!!"!N"$%!A!)!"!F"$%!B!!!"!N"$%!C!!!"!N"&%!D!!!"!N"$%!F!!!"!N"$%!G!!!"!N"$%!I!!!"!N"$%!J!!!"!N"0%!K!!!"!N"$%!M!!!"!N"$%!N!!!"!N"&
%!O!/!"!@"F%!P!!!"!N"$%!Q!!!"!N"(%!R!!!"!N"$%!T!!!"!N"$%!U!!!"!N"$%!W!!!"!N"$%!X!!!"!N"1%!Y!!!"!N"$%!^!!!"!N"$%!_!!!"!N"$%!`!+!"!D"(
%!a!!!"!N"$%!b!!!"!N"(%!c!!!"!N"&%!e!!!"!N"$%!f!!!"!N"&%!h!!!"!N"$%!l!!!"!N"$%!m!!!"!L"*%!o!!!"!N"$%!p!!!"!N":%!q!!!"!N"$%!s!!!"!N"$
%!t!!!"!N"3%!u!4!"!;"3%!v!!!"!N"$%!w!!!"!N"@%!x!!!"!N"$%!y!"!"!8"&%!z!!!"!N"'%!{!!!"!N"5%!|!1!"!>"(%!}!!!"!N"%%!~!!!"!M"/%"$!#!"!L"6
%"'!!!"!J"B%"(!!!"!N"$%"*!!!"!N"%%"-!!!"!N""%".!!!"!G"&%"5!(!"!>";%"6!(!"!G"_%"7!(!"!G"P%":!5!"!:"6%";!2!"!="O%"<!.!"!A"j%"=!*!"!E#)
%">!,!"!C#>%"?!+!"!C"b%"C!5!"!:"O%"D!2!"!=#!%"E!)!"!F#N%"F!)!"!F#^%"G!(!"!F#!%"K!!!"!N#b%"L!!!"!N"x%"M!!!"!N"x%"N!!!"!N#*%"O!!!"!N"u
%"P!!!"!K"X%"R!!!"!N"s%"S!!!"!N#*%"T!!!"!N"}%"U!!!"!?"a%"V!!!"!2"1%"X!!!"!N"S%"Y!!!"!N"q%"Z!!!"!N"p%"^!!!"!J"Y%"_!$!"!>"(%"`!!!"!N"a
%"a!!!"!I"e%"b!!!"!?"F%"|!!!"!C")%#%!)!"!E"-%#+!!!"!F"%%#-!+!"!C"+%#9!(!"!F"#%#?!!!"!D",%#A!*!"!D"*%#F!!!"!F"+%#M!*!"!D"*%#U!(!"!F"!
%#Z!!!"!E"*%#d!+!"!D")%#j!!!"!A".%#l!)!"!F",%#q!!!"!A"=%#s!-!"!A"<%#x!!!"!C"L%#z!-!"!B"N%$!!!!"!@"L%$"!!!"!N"%%$#!-!"!B"L%$(!!!"!?"J
%$)!!!"!N"%%$*!.!"!A"N%$,!!!"!N"O%$-!!!"!N"O%$.!!!"!N"P%$/!!!"!="J%$0!!!"!N"b%$1!/!"!@"N%$2!!!"!N"O%$3!!!"!K"S%$4!!!"!K"'%$9!!!"!K"7
%$:!!!"!N"^%$;!!!"!N"6%$<!!!"!N"*%$>!!!"!N""%$@!!!"!N"L%$M!,!"!B"(%$Q!!!"!M"*%$Y!/!"!?"$%$a!!!"!M""%$c!!!"!M"6%$m!#!"!K"=%$t!!!"!M"'
%$w!*!"!D"/%$x!1!"!>"#%$y!!!"!M"!%$z!!!"!M"3%${!!!"!N"!%%"!!!"!M"=%%#!!!"!N"1%%)!0!"!?"(%%-!(!"!G"-%%2!4!"!;"-%%5!!!"!N"!%%8!-!"!B";
%%P!!!"!2",%%Q!!!"!N#e%%R!!!"!G"%%%S!!!"!D""%%U!!!"!>"I%%V!!!"!N#o%%W!!!"!N"4%%X!+!"!D"0%%Z!!!"!@"H%%^!!!"!N#`%%_!!!"!N$`%%b!*!"!3"'
%%c!!!"!H#1%%d!!!"!N$J%%e!'!"!H$u%%h!$!"!K#q%%i!!!"!N$x%%j!'!"!:%o%%l!&!"!B$r%%m!&!"!I&(%%o!+!"!@%Z%%p!!!"!>"N%%q!!!"!M#m%%r!!!"!N$b
%%t!!!"!@"<%%u!!!"!N#Z%%v!&!"!I$J%%y!!!"!N#1%%z!"!"!M#~%%|!(!"!6"9%%}!2!"!+".%%~!"!"!M#c%&!!(!"!A%#%&"!!!"!I"~%&#!!!%!+#c%&$!.!"!?%.
%&%!'!"!D#t%&'!-!"!B#2%&(!+!"!C%/%&*!/!"!@"L%&+!9!"!2$R%&,!!!"!I"i%&-!(!"!E")%&.!!!"!<"w%&0!!!"!E"U%&2!'!"!G"(%&>!)!"!E"$%&E!!!"!C"(
%&K!+!"!C",%&M!!!"!G"*%&Y!!!"!D"$%&d!!!"!D""%&i!*!"!D"+%&p!!!"!F")%&v!(!"!F")%&x!!!"!C"*%'&!!!"!E""%',!)!"!F")%'.!!!"!A",%'3!-!"!A",
%'5!!!"!A".%':!-!"!B"?%'<!!!"!C"A%'A!-!"!B"N%'C!!!"!@"O%'H!.!"!A"K%'I!!!"!N"%%'J!!!"!?"N%'L!!!"!N"G%'M!!!"!N";%'N!!!"!N"=%'O!/!"!@"9
%'P!!!"!N"O%'Q!!!"!=";%'R!!!"!N"=%'S!!!"!K"G%'Y!!!"!K"#%'Z!!!"!N"I%'a!!!"!N"%%'c!!!"!N"#%'p!!!"!D"&%'t!!!"!M"-%'u!/!"!?"*%'y!!!"!N"*
%'|!!!"!B".%(#!!!"!M"+%($!4!"!;"#%(%!!!"!N"-%(&!!!"!?"#%(*!$!"!J"+%(/!!!"!N"/%(6!!!"!M")%(7!*!"!D".%(8!1!"!>"'%(9!!!"!K"-%(:!!!$!A"(
%(;!!!"!M"%%(<!!!"!M">%(=!!!"!M"G%(>!6!"!9"$%(@!!!"!D"#%(B!!!"!N"8%(C!!!"!N"?%(D!0!"!?",%(I!!!"!N",%(L!&!"!I"@%(M!!!"!I"2%(Q!4!"!;"(
%(R!!!"!D"%%(U!'!"!H"4%(X!!!"!N"1%(Y!!!"!N"(%(m!!!"!8"#%(p!0!"!9"8%(q!!!"!G#q%(r!!!"!D"/%(s!!!"!B"%%(u!.!"!A"a%(v!!!"!N#l%(w!!!"!N"-
%(z!2!"!="P%({!&!"!I#V%(|!!!"!N$I%)!!A!"!."'%)"!7!"!8#0%)#!!!"!N$9%)$!!!"!B$Z%)'!6!"!9#r%)(!$!"!D$m%))!!!"!H%G%)*!A!$!.#@%)+!/!"!@$S
%),!%!"!D&)%).!*!"!?&*%)/!.!"!@"T%)0!!!"!N#p%)1!!!"!K$e%)3!6!"!9":%)4!!!"!N#Q%)5!!!"!M$"%)8!2!"!=#0%)9!!!"!I#x%);!/!"!@"H%)<!I!"!&"/
%)=!3!"!:#`%)>!"!"!B$l%)?!5!"!:"~%)@!1!"!2#q%)A!!!"!F%/%)B!!!"!N#f%)D!!!"!G"~%)E!"!"!G%0%)G!"!"!@"9%)H!)!"!B"a%)I!)!"!F"W%)K!1!"!>"9
%)^!+!"!C"(%)e!!!"!E"$%)k!(!"!F"*%)m!!!"!C"+%)r!*!"!D"#%*!!*!"!D"!%*(!(!"!F"*%*/!!!"!D"+%*5!+!"!C"*%*7!!!"!F"(%*<!)!"!E"!%*I!-!"!B",
%*K!!!"!E")%*P!-!"!B".%*R!!!"!A",%*W!+!"!C"A%*Y!!!"!A"?%*a!.!"!A"N%*c!!!"!A"K%*g!!!"!N"%%*h!/!"!@"N%*j!!!"!@"L%*l!!!"!N"H%*m!!!"!N"=
%*n!!!"!N"O%*o!1!"!>";%*p!!!"!N"=%*q!!!"!?"9%*r!!!"!N"=%*s!#!"!L"G%*t!#!"!L"#%*z!!!"!N"I%*{!!!"!N"#%*|!!!"!N"%%+-!)!"!F"%%+3!!!"!M")
%+4!,!"!C".%+8!!!"!N"-%+;!!!"!?"*%+@!!!"!M"-%+A!/!"!@"#%+B!!!"!N"+%+C!!!"!:""%+G!!!"!M"/%+L!!!"!K"+%+S!!!"!M"%%+T!#!"!L"-%+U!-!"!B"(
%+V!!!"!D".%+W!!!"!="%%+X!!!"!N")%+Y!!!"!N">%+Z!!!"!N"8%+^!*!"!E"#%+`!!!"!8"%%+b!!!"!N"G%+c!!!"!N"?%+d!!!"!N",%+g!!!"!I"0%+i!!!"!>",
%+l!%!"!J"0%+m!!!"!E">%+q!)!#!F"%%+r!!!"!:"4%+u!!!"!N"1%+x!!!"!A"4%+y!!!"!N".%,%!0!"!?"T%,/!<!"!3"<%,0!!!"!M#U%,4!0!"!?"_%,5!!!"!M#V
%,9!.!"!A"Q%,:!!!"!N#O%,;!!!"!N#{%,>!2!"!3"'%,?!&!"!I#1%,@!!!"!N#~%,A!!!"!H$=%,D!!!"!J#q%,E!!!"!N$Z%,F!.!"!;%N%,G!*!"!8#;%,H!'!"!B$S
%,I!!!"!H&+%,K!$!"!@&+%,M!!!"!M#o%,N!!!"!L$9%,P!.!"!A";%,Q!!!"!N#L%,R!!!"!H#R%,U!!!"!N#0%,V!!!"!K#P%,Y!2!"!+".%,Z!!!"!L#M%,^!&!"!A$c
%,`!C!"!(#l%,a!"!"!?%.%,b!$!"!D#Z%,d!!!"!B"z%,e!2!"!="c%,g!!!"!C"@%,i!)!"!F"G%,k!*!"!E"7%,|!!!"!E"-%-%!+!"!C"(%-+!!!"!C"+%--!'!"!G"$
%-2!!!"!F"#%-?!!!"!D"*%-A!*!"!D",%-F!!!"!D")%-M!(!"!F"*%-Z!!!"!C")%-d!)!"!E"*%-j!!!"!E",%-l!-!"!B".%-q!!!"!A"<%-s!-!"!B"=%-x!!!"!A"N
%-z!+!"!C"K%-~!!!"!N"%%.!!!!"!A"L%.#!.!"!A"L%.'!!!"!N"%%.(!!!"!@"M%.*!/!"!@"M%.,!!!"!N"O%.-!!!"!N"O%..!!!"!N"b%./!!!"!?"N%.0!!!"!N"P
%.1!1!"!>"J%.2!!!"!N"O%.3!#!"!L"S%.4!#!"!L"7%.9!#!"!L"'%.:!!!"!N"h%.;!!!"!N"A%.<!!!"!N"!%.>!!!"!N"*%.@!!!"!N"7%.K!!!"!A"(%.R!!!"!:"#
%.V!!!"!M"*%.a!!!"!N"5%.c!!!"!M"!%.h!!!"!J"=%.t!!!"!N"!%.u!!!"!D"/%.v!!!"!="!%.y!!!"!M"'%.z!!!"!N"3%.{!!!"!N"=%/"!!!"!N"!%/#!!!"!N"1
%/$!!!"!>"(%/%!!!!!M"@%/,!!!"!C"-%/5!!!"!A"A%/M!&!"!9".%/N!(!"!G#L%/R!!!"!@"I%/S!!!#!N#f%/W!!!#!<"H%/X!!!"!H#_%/Y!#!"!L$:%/_!!!$!-"$
%/`!!!"!7#-%/a!!!"!N$I%/b!/!"!@$Z%/d!!!Z!*"C%/e!!!%!8#o%/f!(!"!C%$%/g!&!"!I%r%/h!!"2!-#7%/i!!!"!?$m%/j!&!"!D&(%/l!&!"!?%Z%/m!!!"!@"N
%/n!!!"!N#g%/o!&!"!E$/%/q!!!$!8":%/r!"!"!M#W%/s!"!"!M$!%/v!!!"!<#0%/w!&!"!I#u%/z!!!"!%"&%/{!$!"!8#d%/|!+!"!B%!%/~!,!"!3#V%0!!(!"!A%.
%0"!!!"!N#_%0$!'!"!H#)%0%!(!"!D%/%0'!,!"!A"W%0(!"!A!M$i%0)!%!"!A"t%0*!+!"!;"8%0+!!!"!?"T%0/!+"j!<"6%07!!!"!N",%08!!!"!N",%09!!!"!N",
%0:!!!"!D"0%0;!!!"!N"-%0<!!!"!N"-%0=!!!"!N"-%0>!!!"!N",%0?!!!"!N"-%0@!!!"!N"-%0A!*!"!E")%0B!!!"!N",%0C!!!"!N"-%0D!!!"!N",%0E!!!"!N",
%0F!!!"!N",%0G!!!"!C".%0H!!!"!N",%0I!'!"!H"&%0J!!!"!N",%0K!!!"!N",%0L!!!"!N",%0M!!!"!N",%0N!!!"!F"&%0O!!!"!N"-%0R!!!"!N",%0S!!!"!N"-
%0T!!!"!N"-%0V!!!"!N",%0W!!!"!N"-%0X!!!"!N",%0Y!!!"!N",%0Z!!!"!N".%0^!!!"!D"-%0_!!!"!N",%0a!!!"!N",%0b!!!"!N"4%0c!!!"!N",%0d!!!"!N",
%0e!!!"!D"+%0i!!!"!N",%0l!'!"!G"%%0m!!!"!N",%0o!!!"!N",%0p!!!"!N",%0q!!!"!M",%0r!!!"!F"$%0s!!!"!N",%0u!!!"!N",%0v!!!"!N",%0w!!!"!N",
%0x!!!"!N"/%0y!!!"!B",%0}!!!"!N",%1"!(!"!G"+%1#!!!"!N",%1%!!!"!N",%1&!!!"!N",%1'!!!"!N"/%1(!!!"!E"/%1)!!!"!N",%1*!,!"!C".%1+!!!"!N",
%1,!!!"!N",%1-!!!"!N",%1.!!!"!N",%1/!!!"!A"?%10!!!"!N",%11!,!"!C"<%12!!!"!N",%13!!!"!N"O%14!!!"!N"P%15!!!"!N"a%16!!!;!."9%17!!!"!N"O
%18!*!"!E"L%19!!!"!N"O%1:!!!"!N"O%1;!!!"!N"Q%1<!!!"!N"b%1=!!!"!@"P%1>!!!"!N"M%1?!,!"!C"K%1@!!!"!N"M%1A!!!"!N"O%1B!!!"!N"P%1C!!!"!N"b
%1D!!!"!@"N%1E!!!"!N"N%1F!/!"!@"N%1G!!!"!N"M%1H!!!"!N"Q%1I!!!"!N"Q%1J!!!"!N"e%1K!!!"!>"N%1L!!!"!N"N%1M!1!"!>"K%1N!!!"!N"Q%1O!"!"!M"B
%1P!$!"!K"9%1U!"!"!M")%1V!!!"!N"J%1W!!!"!N"A%1X!!!"!N"!%1Z!!!"!N",%1^!3!"!<"'%1_!!!"!N"6%1g!!!"!N",%1h!!!"!N",%1i!!!"!N",%1j!!!"!?")
%1k!!!"!N",%1m!!!"!N",%1n!!!"!N",%1o!!!"!N",%1p!!!"!N",%1q!!!"!<""%1r!!!"!N""%1s!!!"!N"*%1t!!!"!M"-%1u!!!"!N"+%1w!!!"!M"!%1y!!!"!N",
%1{!!!"!N",%1|!!!"!N",%1}!!!"!N"=%2!!!!"!N"#%2#!!!"!N",%2$!!!"!N",%2%!!!"!N",%2&!!!"!J"8%2/!!!"!N",%21!!!"!N",%22!!!"!N",%23!!!"!A"0
%27!!!"!N"(%28!!!"!N"4%29!!!"!K"<%2>!!!"!N""%2?!!!"!N"2%2@!!!"!>"*%2A!!!"!H"?%2H!!!"!C",%2M!!!"!7",%2P!!!"!N"<%2Q!!!"!A"4%2T!!!"!N"!
%2b!&!"!D&(%2g!,!"!C"0%2i!&!"!I#8%2n!"!#!K#W%2s!!!"!G#S%2t!0!"!?#t%2w!!!"!;#-%2x!!!"!N$'%2y!"!%!M$F%2|!!!"!?#P%2}!#!'!H$i%2~!&!"!I%r
%3!!!!"!?$W%3$!&!"!?%Z%3%!!!"!H#.%3&!"!"!M$%%3'!+!"!A"#%3(!!!"!G#C%3)!!!"!N$!%3+!!!"!;##%3,!"!"!M#r%3.!+!"!<"(%30!#!"!9#f%31!+!"!C%"
%33!)!"!@%.%34!!!"!N#Z%36!&!"!I#3%38!'!"!C"d%3:!'!"!?"@%3?!)!"!F$~%3@!.!y!6#U%3A!(!"!C%0%3C!!!o!N#b%3D!&!C!I$f%3F!!!5!N#G%3H!&!"!F"{
%3J!'";!C"W%3K!'"i!A"=%3M!$$T!7!i%3V!!!"!N",%3W!!!"!N",%3X!!!"!N",%3Y!+!"!D"-%3`!!!"!N",%3c!!!"!E"&%3d!!!"!N",%3f!!!"!N",%3g!!!"!N",
%3h!!!"!N",%3i!(!"!G"-%3j!!!"!N",%3k!!!"!C"+%3l!!!"!N",%3m!!!"!N",%3n!!!"!N",%3o!!!"!N",%3p!*!"!E"'%3t!!!"!N",%3x!!!"!N",%3z!!!"!N",
%3{!!!"!N",%3|!!!"!N",%3}!*!"!E"&%3~!!!"!N",%4"!!!"!N",%4#!!!"!N",%4$!!!"!N",%4%!!!"!N",%4&!(!"!G".%4*!!!"!M",%4.!!!"!N",%40!!!"!N"5
%41!!!"!N",%42!!!"!N",%43!+!"!D"(%44!!!"!N",%45!!!"!F"$%46!!!"!N",%47!!!"!N",%48!!!"!N",%49!!!"!N"-%4:!)!"!F"%%4>!!!"!N"-%4B!!!"!N",
%4D!!!"!N",%4E!!!"!N",%4F!!!"!N"/%4G!-!"!B"/%4H!!!"!N",%4I!!!"!E")%4J!!!"!N",%4K!!!"!N",%4L!!!"!N",%4M!!!"!N"/%4N!-!"!B"0%4O!!!"!N",
%4P!!!"!A"+%4Q!!!"!N",%4R!!!"!N"C%4S!!!"!N"E%4T!!!"!N"E%4U!+!"!D"C%4V!!!"!N"E%4W!!!"!A">%4X!!!"!N"E%4Y!!!"!N"O%4Z!!!"!N"P%4^!!!"!M"X
%4_!-!"!B"O%4`!!!"!N"M%4a!!!"!A"I%4b!!!"!N"L%4c!!!"!N"O%4d!!!"!L"Q%4e!!!"!N"e%4f!/!"!@"N%4g!!!"!@"N%4h!!!"!@"L%4i!!!"!N"P%4j!!!"!N"I
%4k!!!"!N"A%4l!!!"!N"P%4m!1!"!>"<%4n!!!"!N">%4o!!!"!?":%4p!!!"!N">%4q!%!"!J";%4r!"!"!M"#%4z!!!"!N"%%5&!-"-!/!5%5(!!!"!N"-%5)!!!"!N",
%5*!!!"!N"-%5+!)!"!F"(%5,!!!"!N"/%5.!!!"!N",%5/!!!"!N",%50!!!"!N",%51!!!"!N"=%52!,!"!C"/%56!!!"!N"0%59!!!"!@"*%5:!!!"!N",%5<!!!"!N",
%5=!!!"!N",%5>!!!"!N"5%5@!!!"!N"+%5A!!!"!;""%5B!!!"!N",%5C!!!"!N",%5D!!!"!N",%5E!!!"!N"6%5J!!!"!K"+%5N!!!"!N",%5P!!!"!N",%5Q!!!"!N"=
%5R!#!"!L"0%5S!!!"!N"0%5T!!!"!D"-%5V!!!"!N",%5W!!!"!N"K%5X!!!"!N"C%5Y!)!"!C"%%5Z!!!"!N"9%5^!!!"!8"&%5`!!!"!N"G%5a!!!"!N"@%5b!"!"!M"-
%5c!!!"!N"-%5d!!!"!N":%5g!!!"!>"-%5j!!!"!N"-%5k!!!"!M"8%5o!!!"!N"N%5p!!!"!L"N%5r!!!"!N"M%5s!!!"!N"M%5u!!!"!L"K%5v!!!"!N"Q%5w!!!"!N"M
%5x!!!"!N"O%5y!!!"!N"L%5z!!!"!N"N%5{!!!"!N"L%5|!!!"!N"P%5}!!!"!N"L%5~!!!"!N"N%6!!!!"!N"O%6#!!!"!N")%6$!!!"!N")%6%!!!"!N")%6&!!!"!E")
%6'!!!"!N")%6(!+!"!D"&%6)!!!"!N")%6*!!!"!N")%6+!!!"!N""%6-!!!"!C"*%6.!!!"!N")%60!!!"!N")%61!!!"!N")%62!!!"!N")%63!!!"!N"*%64!!!"!F"&
%65!!!"!N")%67!!!"!N")%68!!!"!N")%69!!!"!N")%6:!!!"!N"+%6;!!!"!D"-%6<!!!"!N")%6=!*!"!E"!%6>!!!"!N")%6?!!!"!N"2%6@!!!"!N")%6A!!!"!N")
%6B!!!"!D"+%6C!!!"!N")%6D!(!"!G""%6E!!!"!N")%6F!!!"!N")%6G!!!"!N")%6H!!!"!N")%6I!!!"!F"#%6J!!!"!N"*%6L!!!"!N")%6M!!!"!N")%6N!!!"!N")
%6O!!!"!N",%6P!!!"!C".%6Q!!!"!N")%6R!)!"!F"*%6S!!!"!N")%6T!!!"!N")%6U!!!"!N")%6V!!!"!N",%6W!!!"!E"0%6X!!!"!N")%6Z!!!"!N")%6^!!!"!N")
%6_!!!"!N")%6`!!!"!N")%6a!!!"!A"?%6b!!!"!N")%6c!-!"!B"=%6d!!!"!N")%6e!!!"!N"L%6f!!!"!N"N%6g!!!"!N"J%6h!!!#!3"P%6i!!!"!N"L%6j!+!"!D"K
%6k!!!"!N"L%6l!!!"!N"L%6m!!!"!N"N%6n!!!"!N"_%6o!!!"!A"O%6p!!!"!N"K%6q!-!"!B"L%6r!!!"!N"J%6s!!!"!N"K%6t!!!"!N"L%6u!!!"!M"_%6v!!!"!@"N
%6w!!!"!N"M%6x!/!"!@"L%6y!!!"!M"J%6z!!!"!N"Q%6{!!!"!N"K%6|!!!"!N"X%6}!!!"!?"G%6~!!!"!N"P%7!!1!"!>"J%7"!!!"!N"O%7#!#!"!L">%7)!#!"!L"'
%7*!!!"!N")%7+!!!"!N")%7,!!!"!N")%7-!!!"!<"(%7.!!!"!N"+%70!!!"!N")%71!!!"!N")%72!!!"!N")%73!!!"!N")%74!!!"!;"$%75!!!"!N"*%77!!!"!N")
%78!!!"!N")%79!!!"!N")%7:!!!"!N":%7<!!!"!N""%7>!!!"!N")%7?!!!"!N")%7@!!!"!N")%7A!!!"!J"9%7E!!!"!N")%7F!!!"!N")%7G!!!"!N")%7H!!!"!B".
%7J!!!"!N"&%7K!!!"!N"3%7L!!!"!J"=%7O!!!"!N"!%7P!!!"!N"/%7Q!!!"!>"$%7R!(!"!G"%%7S!!!"!N",%7^!!!"!N"/%7a!+!"!D"-%7b!!!"!N",%7d!!!"!N",
%7e!!!"!N",%7f!!!"!N",%7g!!!"!A".%7h!!!"!N"/%7i!)!"!F"0%7j!!!"!N",%7k!!!"!N",%7l!!!"!N",%7m!!!"!N",%7n!!!"!A"=%7o!!!"!N",%7p!-!"!B">
%7q!!!"!N",%7r!!!"!N"O%7s!!!"!N"O%7t!!!"!N"O%7u!!!"!C"K%7v!!!"!N"M%7w!-!"!B"Q%7x!!!"!N"O%7y!!!"!N"K%7z!!!"!N"J%7{!!!"!N"Q%7|!!!"!A"L
%7}!!!"!N"a%7~!-!"!B"P%8!!!!"!N"M%8"!!!"!N"M%8#!!!"!N"K%8$!!!"!N"P%8%!!!"!?"M%8&!!!"!M"b%8'!.!"!A"N%8(!!!"!N"L%8)!!!"!N"Q%8*!!!"!N"Q
%8+!!!"!@"N%8,!!!"!="J%8-!!!"!N"e%8.!/!"!@"N%8/!!!"!;"Q%80!!!"!J"T%86!!!"!L"8%87!!!"!N"=%88!!!"!N"!%89!!!"!E""%8;!!!"!N"5%8=!!!"!N"d
%8E!!!"!N",%8F!!!"!N",%8G!!!"!N",%8I!!!"!N",%8J!,!"!C"(%8K!!!"!N",%8L!!!"!N",%8M!!!"!N",%8N!!!"!N"+%8S!!!"!N",%8V!.!"!A"#%8W!!!"!N",
%8Y!!!"!N",%8Z!!!"!N",%8^!!!"!N"$%8`!!!"!N"=%8b!!!"!N",%8c!!!"!N",%8d!!!"!N",%8j!#!"!L">%8n!!!"!N",%8p!!!"!N",%8q!!!"!N"(%8t!*!"!E"1
%8u!'!"!H";%8v!!!"!N",%8w!!!$!N"1%8x!!!"!N"!%8|!+!"!D"3%8}!!!"!N">%8~!!!"!N"2%9%!1!"!>"!%9&!0!"!?"+%9*!!!"!N"A%9/!)!"!F"1%91!!!"!N"(
%92!"!"!F"J%95!"!"!M"7%9@!&!"!A$_%9F!)!"!A"9%9H!!!"!N#O%9J!!!"!F"A%9M!!!"!N#c%9N!&!"!I"#%9O!"!"!M"G%9R!!!"!L#T%9S!!!$!N#r%9T!!!"!I"C
%9U!&!"!E"+%9V!!!"!G#-%9W!!!"!N$'%9X!!!"!N$u%9Y!&!"!I"*%9^!$!"!K#Q%9_!!!"!N$l%9`!'!"!H%o%9b!&!"!I&(%9d!+!"!?%Y%9e!!!"!F#4%9f!!!"!L$N
%9g!+!"!A"3%9h!!!"!H#C%9i!"!"!M"F%9k!!!"!G#&%9l!"!"!M$#%9o!!!"!N#c%9p!)!"!=%$%9q!$!"!5#f%9r!-!"!B%.%9s!&!"!A#f%9u!'!"!H#2%9w!'!"!H"P
%9x!'!"!C"+%9~!'!"!D${%:!!"!"!,$d%:"!+!"!D%/%:$!!!"!A$J%:%!5!"!9$C%:'!'!"!H#L%:)!&!"!I"q%:+!&!"!F"E%:,!&!"!D"(%:5!!!"!N",%:6!!!"!N",
%:7!!!"!N",%:8!)!"!F"%%:9!!!"!N"-%::!!!"!N"-%:;!!!"!N"-%:<!!!"!N",%:=!!!"!N"-%:>!!!"!N"-%:?!!!"!="-%:@!!!"!N",%:A!!!"!N"-%:B!!!"!N",
%:C!!!"!N",%:D!!!"!N",%:E!+!"!D",%:F!!!"!N",%:G!!!"!G"-%:H!!!"!N",%:I!!!"!N",%:J!!!"!N",%:K!!!"!N",%:M!!!"!M"!%:P!!!"!N",%:Q!!!"!N"*
%:R!!!"!N""%:S!!!"!D"'%:T!!!"!N",%:U!!!"!M"-%:V!!!"!N",%:W!!!"!N",%:X!!!"!N",%:Z!!!"!M",%:^!!!"!D"&%:_!!!"!N",%:`!!!"!N",%:a!!!"!N",
%:b!!!"!N",%:c!*!"!E"+%:g!!!"!N"(%:j!!!"!F"!%:k!!!"!N",%:m!!!"!N"5%:n!!!"!N",%:o!!!"!N",%:q!!!"!N",%:r!!!"!C",%:s!!!"!N",%:t!!!"!N",
%:u!!!"!N",%:v!!!"!N"-%:{!!!"!N"-%:~!!!"!E"&%;!!!!"!N",%;#!!!"!N",%;$!!!"!N",%;%!!!"!N",%;&!)!"!F")%;'!!!"!N"/%;(!!!"!A"/%;)!!!"!N",
%;*!!!"!N",%;+!!!"!N",%;,!!!"!N",%;-!-!"!B",%;.!!!"!N"/%;/!!!"!A"0%;0!!!"!N",%;1!!!"!N"E%;2!!!"!N"B%;3!!!"!N"E%;4!-!"!B">%;5!!!"!N"E
%;6!!!"!C"C%;7!!!"!N"E%;8!!!"!N"K%;9!!!"!N"J%;:!!!"!N"O%;;!-!"!B"K%;<!!!"!N"V%;=!!!,!2"E%;>!!!"!N"M%;?!!!"!N"L%;@!!!"!N"M%;A!!!"!N"Q
%;B!.!"!A"L%;C!!!"!N"d%;D!!!"!?"N%;E!!!"!N"L%;F!!!"!N"G%;G!!!"!N"<%;H!!!"!N"@%;I!/!"!@":%;J!!!"!N"P%;K!!!"!="<%;L!!!"!N">%;M!!!"!L"A
%;S!!!"!L"#%;T!!!"!N"C%;X!!!"!N"%%;Z!!!"!N"#%;e!!!"!N"-%;f!!!"!N",%;g!!!"!N"/%;i!!!"!N"-%;j!!!"!D")%;k!!!"!N",%;l!!!"!N",%;m!!!"!N",
%;n!!!"!N"-%;o!/!"!@"*%;p!!!"!N"-%;q!!!"!N"-%;r!!!"!N"-%;s!!!"!N"=%;t!!!"!N"-%;u!!!"!N"-%;v!!!"!B"/%;w!!!"!N",%;x!!!"!N"-%;y!!!"!N",
%;z!!!"!N",%;{!!!"!N",%;}!!!"!N"<%;~!!!"!@"$%<!!!!"!N",%<"!!!"!N",%<#!!!"!N",%<$!#!"!L"+%<)!!!"!N"6%<-!!!"!N",%</!!!"!N",%<0!!!"!N"-
%<1!*!"!E"-%<2!2!"!="(%<3!!!"!K"0%<4!!!"!@")%<5!!!"!N"=%<6!!!"!N"K%<7!#!"!L"G%<8!7!"!8"&%<:!!!"!E"&%<<!!!"!N"C%<=!!!"!N"@%<>!0!"!?"-
%<?!%!"!J"5%<C!!!"!N"-%<F!)!"!F"@%<G!!!"!I"5%<K!6!"!9")%<L!!!"!F"%%<O!-!"!B"B%<R!!!!!N"2%<S!!!"!N",%<T!1!"!>"$%<d!!!"!B"V%<f!!!"!I#f
%<g!!!"!F"2%<h!!!"!C"S%<k!"!"!M#g%<m!%!"!J"3%<p!'!"!H#Q%<q!!!"!>$$%<t!3!"!<#,%<u!!!"!N#v%<v!!!"!N$Q%<y!/!"!@#R%<z!$!"!K$R%<{!!!"!H%G
%<|!/!"!@$@%<}!%!"!D&(%=!!*!"!?&*%="!&!"!H#Q%=#!!!"!L$b%=$!"!"!B"9%=%!'!"!H#G%=&!!!"!M"*%=(!3!"!<#%%=)!!!"!L#y%=-!3!"!:#b%=.!!!"!C$l
%=/!2!"!=#B%=0!#!"!C%.%=1!!!"!M#`%=3!!!"!H"~%=5!%!"!C"9%=<!!!"!D$m%==!3!3!<#L%=>!#!"!D%0%=@!!!"!M#l%=A!!!"!I$1%=C!!!C!M#<%=E!!!"!H"Y
%=G!%!"!D",%=P!!!"!N")%=Q!!!"!N")%=R!!!"!N")%=S!!!"!D"'%=W!!!"!N")%=^!!!"!N")%=`!!!"!N")%=a!!!"!N")%=b!!!"!N")%=c!!!"!D"'%=d!!!"!N")
%=f!!!"!N")%=g!!!"!N")%=h!!!"!N")%=i!!!"!N",%=j!!!"!D"-%=n!!!"!N")%=q!*!"!E""%=r!!!"!N")%=t!!!"!N")%=u!!!"!N")%=v!!!"!N")%=w!!!"!D"-
%=x!!!"!N")%=z!!!"!N")%={!!!"!N")%=|!!!"!N"(%>$!!!"!N")%>'!)!"!F"!%>(!!!"!N")%>*!!!"!N")%>+!!!"!N")%>,!!!"!N")%>-!!!"!C"$%>.!!!"!N")
%>0!!!"!N")%>1!!!"!N"*%>2!!!"!N"*%>3!!!"!N"*%>4!!!"!C"-%>8!!!"!N"*%>;!+!"!D",%><!!!"!N"*%>>!!!"!N")%>?!!!"!N")%>@!!!"!N"*%>A!!!"!B"0
%>B!!!"!N")%>D!!!"!N")%>E!!!"!N")%>F!!!"!N")%>G!!!"!N")%>H!!!"!A":%>I!!!"!N")%>J!-!"!B"8%>K!!!"!N")%>L!!!"!N"K%>M!!!"!N"K%>N!!!"!N"I
%>O!!!"!A"O%>P!!!"!N"K%>Q!-!"!B"N%>R!!!"!N"K%>S!!!"!N"L%>T!!!"!N"M%>U!!!"!N"Y%>V!!!*!+"E%>W!!!"!N"K%>X!.!"!A"L%>Y!!!"!N"J%>Z!!!"!N"J
%>^!!!"!N"K%>_!!!"!N"_%>`!!!"!@"O%>a!!!"!N"L%>b!.!"!A"K%>c!!!"!N"I%>d!!!"!M"K%>e!!!"!M"L%>f!!!"!N"_%>g!!!"!@"M%>h!!!"!N"J%>i!/!"!@"J
%>j!!!"!N"K%>k!!!"!N"N%>l!!!"!N"K%>m!!!"!N"_%>n!!!"!?"J%>o!!!"!N"P%>p!1!"!>"J%>q!!!"!N"P%>r!!!"!N"@%>v!!!"!N")%>x!!!"!N",%?"!!!"!N")
%?#!!!"!N"(%?$!!!"!N"!%?&!!!"!N")%?(!!!"!N")%?)!!!"!N")%?*!!!"!N")%?+!!!"!N")%?,!!!"!B"0%?0!!!"!N",%?3!+!"!D"'%?4!!!"!N")%?6!!!"!N")
%?7!!!"!N")%?8!!!"!N")%?9!!!"!@"(%?:!!!"!N"+%?<!!!"!N")%?=!!!"!N")%?>!!!"!N")%??!!!"!N")%?@!!!"!:"$%?D!!!"!N"+%?H!!!"!N")%?J!!!"!N")
%?K!!!"!N")%?L!!!"!N"9%?M!!!"!<"!%?N!!!"!N"'%?P!!!"!N")%?Q!!!"!N")%?R!!!"!N"$%?S!!!"!N":%?W!!!"!N")%?X!!!"!N")%?Y!!!"!N")%?Z!!!"!H"=
%?a!!!"!N"-%?b!!!"!N")%?c!!!"!N")%?d!!!"!A"%%?f!!!"!N"%%?g!!!"!N"+%?h!!!"!L"@%?l!!!"!N"3%?m!!!"!A"-%@%!&!"!I%;%@&!&!"!F%s%@'!&!"!F&(
%@(!)!"!F&$%@)!'!"!B%5%@*!!!"!J%0%@+!.!"!7$d%@,!!!%!;#7%@-!5!"!:%K%@/!!!"!C#e%@0!!!'!H$M%@2!&!"!.#N%@4!!!"!8"^%@5!(!"!G"f%@6!!!"!%"Y
%@7!!!"!J#7%@;!1!"!>$W%@<!*!"!E%.%@=!!!"!G#I%@>!!!"!9#R%@?!!!"!I#V%@B!*!"!3"R%@C!'!"!A&)%@M!!!"!;"J%@N!+!"!D"%%@Q!!!"!3"_%@R!!!"!M"n
%@U!"!"!L$A%@W!!!"!9#U%@X!0!"!?$W%@Y!!!P!D#@%@Z!*!"!E%/%@^!,!"!5"$%@_!!!$!N#m%@`!#!"!D$d%@a!!!=!/"<%@b!+!D!6"J%@p!!!"!N")%@q!!!"!N")
%@r!!!"!N")%@s!+!"!D"+%@t!!!"!N")%@u!!!"!E"#%@v!!!"!N")%@w!!!"!N")%@x!!!"!N")%@y!!!"!N")%@z!(!"!G"%%@{!!!"!N")%@|!!!"!C""%@}!!!"!N")
%@~!!!"!N")%A!!!!"!N"&%A"!!!"!N")%A#!*!"!E"'%A$!!!"!N")%A&!!!"!N")%A'!!!"!N")%A(!!!"!N")%A)!!!"!N")%A*!*!"!E"%%A+!!!"!N")%A-!!!"!N")
%A.!!!"!N")%A/!!!"!N")%A0!!!"!N")%A1!(!"!G"-%A2!!!"!N")%A4!!!"!N")%A5!!!"!N"2%A6!!!"!N")%A7!!!"!N")%A8!+!"!D",%A9!!!"!N")%A:!!!"!F"%
%A;!!!"!N")%A<!!!"!N")%A=!!!"!N")%A>!!!"!N"*%A?!)!"!F"%%A@!!!"!N"*%AB!!!"!N")%AC!!!"!N")%AD!!!"!N")%AE!!!"!N",%AF!-!"!B"/%AG!!!"!N")
%AH!!!"!E")%AI!!!"!N")%AJ!!!"!N")%AK!!!"!N")%AL!!!"!N",%AM!-!"!B"0%AN!!!"!N")%AO!!!"!A"'%AP!!!"!N")%AQ!!!"!N"@%AR!!!"!N"B%AS!!!"!N"B
%AT!+!"!D"D%AU!!!"!N"B%AV!!!"!A"?%AW!!!"!N"B%AX!!!"!N"L%AY!!!"!N"N%AZ!!!"!M"V%A^!.!"!A"O%A_!!!"!N"L%A`!!!"!A"J%Aa!!!"!N"J%Ab!!!"!N"R
%Ac!!!"!N"S%Ad!!!"!N"d%Ae!/!"!@"N%Af!!!"!N"N%Ag!!!"!@"L%Ah!!!"!N"O%Ai!!!"!N"J%Aj!!!"!N">%Ak!!!"!N"O%Al!1!"!>";%Am!!!"!N"=%An!!!"!?"9
%Ao!!!"!N">%Ap!&!"!I";%Aw!!!"!N")%Ax!!!"!N")%Ay!!!"!N"*%Az!)!"!F"(%A{!!!"!N"0%A}!!!"!N")%A~!!!"!N")%B!!!!"!N")%B"!!!"!N":%B#!+!"!D"/
%B$!!!"!N".%B%!!!"!?"*%B&!!!"!N")%B'!!!"!N")%B(!!!"!N")%B)!!!"!N"1%B+!!!"!N"+%B-!!!"!N")%B.!!!"!N")%B/!!!"!N")%B0!!!"!N"3%B2!!!"!J"+
%B4!!!"!N")%B5!!!"!N")%B6!!!"!N"<%B7!$!"!K"0%B8!!!"!D"-%B9!!!"!N".%B:!!!"!N"H%B;!!!"!N">%B<!*!"!@"!%B=!!!"!7"!%B>!!!"!M"F%B?!!!"!N"=
%B@!#!"!L"*%BA!!!"!<"%%BE!!!"!N")%BF!!!"!N")%BG!!!"!N")%BH!!!"!N")%BI!+!"!D"(%BM!!!"!N")%BQ!!!"!N")%BS!!!"!N")%BT!!!"!N")%BU!!!"!M")
%BV!,!"!C"(%BW!!!"!N".%BY!!!"!N")%BZ!!!"!N")%B^!!!"!N")%B_!!!"!N"9%B`!,!"!C"/%Bd!!!"!N"-%Bg!!!"!@")%Bh!!!"!N")%Bj!!!"!N")%Bk!!!"!N"%
%Bl!!!"!N"9%Bm!.!"!A"'%Bn!!!"!N",%Bo!!!"!<"$%Bp!!!"!N")%Bq!!!"!N")%Br!!!"!N")%Bs!!!"!N"7%Bu!!!"!N")%Bw!!!"!N")%Bx!!!"!N")%By!!!"!N")
%Bz!!!"!N"0%B|!!!"!H"*%B~!!!"!N")%C!!!!"!N")%C"!!!"!N"=%C#!&!"!I"/%C$!!!"!D"-%C%!!!"!N"1%C&!!!"!N">%C'!!!"!N"A%C(!*!"!C""%C)!!!"!9"#
%C*!!!"!N"D%C+!!!"!N"B%C,!"!"!M"0%C/!!!"!A"0%CG!!!"!@%.%CH!'!"!8#D%CJ!@!"!*">%CK!5!"!:#I%CM!#!"!L#b%CN!"!"!C$i%CO!!!"!M#B%CP!!!"!M"j
%CR!/!"!@"v%CS!5!"!("a%CX!$!"!/$*%CY!&!"!C&+%CZ!.!"!8"r%C^!"!"!G%#%C_!!!"!G%s%C`!!!"!H",%Ca!!!"!H%N%Cb!+!"!D$r%Cc!+!"!A#;%Cd!&!"!I#p
%Ce!$!"!J$C%Cg!A!"!.$d%Cn!!!"!N"7%Cq!3!"!:"x%Cr!!!"!M#)%Cu!!!"!N#G%Cw!%!"!J$_%Cx!!!"!L$n%Cy!4!"!;#U%Cz!!!"!C%0%C|!+!"!;$=%C}!!!"!1#r
%C~!1!"!0"0%D!!!!"!,"V%D/!!!"!N")%D0!!!"!N")%D1!!!"!N")%D2!!!"!C""%D3!!!"!N")%D4!)!"!F"-%D5!!!"!N")%D6!!!"!N")%D7!!!"!N")%D:!!!"!N")
%D;!+!"!D"+%D<!!!"!N")%D=!!!"!N")%D>!!!"!N")%D?!!!"!N")%DA!!!"!N")%DB!'!"!H"&%DC!!!"!N")%DD!!!"!N")%DE!!!"!N")%DF!!!"!N")%DG!!!"!D",
%DH!!!"!N"(%DI!*!"!E"#%DJ!!!"!N")%DK!!!"!N"2%DL!!!"!N")%DM!!!"!N")%DN!!!"!F"(%DO!!!"!N")%DP!*!"!E"'%DQ!!!"!N")%DR!!!"!N")%DS!!!"!N")
%DT!!!"!N")%DV!!!"!N")%DW!(!"!G"$%DX!!!"!N"*%DY!!!"!N")%DZ!!!"!N")%D^!!!"!N")%D_!!!"!E"*%D`!!!"!N",%Da!+!"!D"-%Db!!!"!N")%Dc!!!"!N")
%Dd!!!"!N")%De!!!"!N")%Df!!!"!A".%Dg!!!"!N")%Dh!)!"!F"!%Di!!!"!N")%Dj!!!"!N")%Dk!!!"!N")%Dl!!!"!N")%Dm!!!"!A"=%Dn!!!"!N")%Do!-!"!B"?
%Dp!!!"!N")%Dq!!!"!N"L%Dr!!!"!N"L%Ds!!!"!N"L%Dt!!!"!C"L%Du!!!"!N"J%Dv!-!"!B"Q%Dw!!!"!N"L%Dx!!!"!N"J%Dy!!!"!N"H%Dz!!!"!N"M%D{!!!"!@"L
%D|!!!"!N"_%D}!-!"!B"P%D~!!!"!N"I%E!!!!"!N"K%E"!!!"!N"I%E#!!!"!N"P%E$!!!"!?"N%E%!!!"!M"_%E&!.!"!A"N%E'!!!"!N"H%E(!!!"!N"P%E)!!!"!N"O
%E*!!!"!N"J%E+!!!"!="C%E,!!!"!N"b%E-!/!"!@"N%E.!!!"!N"P%E/!!!"!H"S%E5!!!"!K"7%E6!!!"!N")%E7!!!"!N")%E8!!!"!N"+%E:!!!"!N")%E;!-!"!B"(
%E<!!!"!N")%E=!!!"!N")%E>!!!"!N")%E?!!!"!N"*%EA!!!"!N")%EB!/!"!@"$%EC!!!"!N")%ED!!!"!N")%EE!!!"!N")%EF!!!"!N""%EH!!!"!N":%EJ!!!"!N")
%EK!!!"!N")%EL!!!"!N")%EO!$!"!K"?%EQ!!!"!N")%ER!!!"!N")%ES!!!"!N"&%EU!*!"!E"/%EV!!!"!N")%EW!!!"!N"3%EX!!!"!N"!%E^!!!"!N"=%E_!!!"!N"/
%Ea!2!"!="&%Ee!!!"!N")%Ef!!!"!N")%Eg!!!"!N")%Eh!!!"!N"+%Ei!!!"!C"(%Em!!!"!M"*%Ep!,!"!C"0%Eq!!!"!N")%Es!!!"!N")%Et!!!"!N")%Eu!!!"!N"+
%Ew!!!"!N")%Ex!-!"!B"(%Ey!!!"!N")%Ez!!!"!N")%E{!!!"!N")%E|!!!"!N",%F#!!!"!N")%F&!.!"!A"$%F'!!!"!N")%F)!!!"!N")%F*!!!"!N")%F+!!!"!N"'
%F-!!!"!N"9%F.!2!"!="!%F/!!!"!N")%F0!!!"!N")%F1!!!"!N")%F4!!!"!N";%F6!!!"!N")%F7!!!"!N")%F8!!!"!N"'%F;!&!"!I"=%F=!!!"!N")%F>!!!"!N")
%F?!!!"!N"$%FA!*!"!E",%FB!!!"!N")%FC!!!"!N"+%FG!!!"!N"A%FH!!!"!N"3%FL!-!"!B"-%Fc!&!"!F%N%Fd!)!"!8%e%Fe!&!"!I%o%Ff!'!"!H&6%Fg!&!"!C&(
%Fh!&!"!I"R%Fi!!!"!.$b%Fj!$!"!@#8%Fk!!!"!D%-%Fm!!!"!H#i%Fn!!!"!J$Q%Fp!=!"!-#L%Fs!!!"!>"Z%Ft!!!"!N"p%Fu!2!"!'"Y%Fv!!!"!N#8%Fy!*!"!E$U
%Fz!.!"!A%.%F{!"!"!8#E%F|!!!"!J#T%F}!0!"!9#{%G"!&!"!*"^%G%!9!"!*%&%G,!!")!A!`%G-!!!"!N"L%G0!$!.!8"_%G1!!!"!N"w%G4!!!"!M#C%G6!!!#!I#U
%G7!)!"!F$S%G8!!!"!9$8%G9!+!"!D%/%G:!!!"!*"5%G;!(!"!<$&%G<!=!"!2$C%G=!2!"!,"s%G>!B!.!-"C%GL!!!"!N")%GM!!!"!N")%GN!!!"!N")%GO!)!"!F"#
%GP!!!"!N")%GQ!!!"!<"+%GR!!!"!N")%GS!!!"!N")%GT!!!"!N")%GU!!!"!N")%GW!!!"!N")%GX!!!"!G"$%GY!!!"!N")%GZ!!!"!N")%G^!!!"!N")%G_!!!"!N"&
%Ga!!!"!N")%Gb!!!"!D"'%Gc!!!"!N")%Gd!!!"!N")%Ge!!!"!N")%Gf!!!"!N")%Gh!!!"!N")%Gi!!!"!D"%%Gj!!!"!N")%Gk!!!"!N")%Gl!!!"!N")%Gm!!!"!N")
%Gn!*!"!E"+%Go!!!"!N"%%Gp!!!"!F""%Gq!!!"!N")%Gr!!!"!N"2%Gs!!!"!N")%Gt!!!"!N")%Gv!!!"!N")%Gw!!!"!C"-%Gx!!!"!N")%Gy!!!"!N")%Gz!!!"!N")
%G{!!!"!N"*%G}!!!"!N"*%G~!!!"!E"&%H!!!!"!N")%H"!!!"!N")%H#!!!"!N")%H$!!!"!N")%H%!)!"!F")%H&!!!"!N",%H'!!!"!A"/%H(!!!"!N")%H)!!!"!N")
%H*!!!"!N")%H+!!!"!N")%H,!-!"!B",%H-!!!"!N")%H.!!!"!A",%H/!!!"!N")%H0!!!"!N"B%H1!!!"!N"@%H2!!!"!N"B%H3!-!"!B"?%H4!!!"!N"B%H5!!!"!C"D
%H6!!!"!N"B%H7!!!"!N"I%H8!!!"!N"G%H9!!!"!N"N%H:!-!"!B"K%H;!!!"!N"T%H<!!!,!2"E%H=!!!"!N"I%H>!!!"!N"P%H?!!!"!N"M%H@!!!"!N"P%HA!.!"!A"K
%HB!!!"!N"d%HC!!!"!?"N%HD!!!"!N"O%HE!!!"!N"H%HF!!!"!N"<%HG!!!"!N">%HH!/!"!@"9%HI!!!"!N"O%HJ!!!"!=";%HK!!!"!N">%HL!!!"!K"A%HR!!!"!K"#
%HS!!!"!N")%HT!!!"!N")%HU!!!"!N"/%HW!!!"!N"*%HX!!!"!C"(%HY!!!"!N")%HZ!!!"!N")%H^!!!"!N")%H_!!!"!N".%H`!/!"!@"*%Ha!!!"!N":%Hb!!!"!C"/
%Hc!!!"!N")%Hd!!!"!N")%He!!!"!N")%Hf!!!"!N"+%Hh!!!"!N"9%Hi!!!#!?""%Hj!!!"!N")%Hk!!!"!N")%Hl!!!"!N")%Hm!$!"!K"*%Ho!!!"!N"3%Hq!!!"!N")
%Hr!!!"!N")%Hs!!!"!N".%Ht!*!"!E"-%Hu!!!"!J"0%Hv!!!"!N"<%Hw!!!"!N"H%Hx!$!"!K"F%Hy!9!"!6""%Hz!!!"!D"!%H{!!!"!N">%H|!!!"!N"8%H}!0!"!?")
%H~!!!"!N"%%I$!!!"!N"*%I%!!!"!N")%I&!!!"!N")%I'!!!"!N")%I,!!!"!N")%I/!!!#!5"&%I0!!!"!N")%I2!!!"!N")%I3!!!"!N")%I4!!!"!N"/%I6!!!"!N")
%I7!!!"!@"(%I8!!!"!N")%I9!!!"!N")%I:!!!"!N")%I;!!!"!N"-%I<!.!"!A")%I@!!!"!N"9%IC!!!"!B"/%ID!!!"!N")%IF!!!"!N")%IG!!!"!N")%IH!!!"!N")
%II!2!"!="$%IJ!!!"!N"9%IK!!!"!@"'%IL!!!"!N")%IM!!!"!N")%IN!!!"!N")%IO!!!"!N")%IQ!!!"!N"7%IS!!!"!N")%IT!!!"!N")%IU!!!"!N")%IV!&!"!I""
%IX!!!"!M"3%IZ!!!"!N")%I^!!!"!N")%I_!!!"!N"0%I`!+!"!D"-%Ia!!!"!H"/%Ib!!!"!N"=%Ic!!!"!N">%Id!"!"!M"D%Ie!7!"!8"#%If!!!"!D""%Ig!!!"!N"A
%Ih!!!"!N"B%Ii!-!"!B"0%Il!!!"!N"/%I~!!!"!D%/%J"!!!"!=$m%J#!5!"!:#q%J$!!!"!F"v%J%!&!"!I#I%J&!$!"!J#Y%J(!%!"!J#_%J*!!!"!H%;%J+!!!"!9#,
%J,!#!"!F%H%J-!!!"!E&-%J.!#!"!F&)%J/!&!"!B"J%J0!*!"!7$b%J1!3!"!<#8%J2!$!"!K$r%J4!+!"!C#q%J5!&!"!I$B%J7!;!"!/$*%J9!5!"!:#"%J:!H!"!'"^
%J=!2!"!3"H%JH!!!"!>#"%JK!-!"!B"y%JL!!!"!N#>%JO!!!"!N#g%JQ!5!"!:#~%JR!!!"!>$r%JS!,!5!C$N%JT!!!"!E%0%JU!0!"!/"!%JV!!!7!N#^%JW!(!"!B$!
%JX!?!#!0"6%Jr!!!"!D"%%Js!"!"!M"(%Jx!!!"!N"?%Jy!!!"!N"2%Jz!!!"!N"9%J{!!!"!N"2%J|!!!"!M"0%K!!!!"!N"-%K%!!!"!N"+%K(!!!"!N"!%K-!!!"!>"&
%K4!!!"!?"!%K6!!!"!N"!%K;!"!"!A"4%K<!)!"!F"'%L'!!!"!N"$%LM!!!"!N"*%LN!!!"!N")%LO!!!"!N"0%LP!!!"!N"&%L^!!!"!N"&%Lc!,!"!C"+%Ld!!!"!>",
%MS!!!"!N"-%MX!!!"!M"$%MY!!!"!N""%MZ!$!"!K"*%M}!!!"!N"/%M~!!!"!N"/%N!!!!"!N"&%N"!!!"!N"/%N0!!!"!N"&%N1!0!"!?"-%N2!!!"!A"+%O&!!!"!N".
%O)!!!"!K"+%O*!!!"!N""%O+!"!"!M"#%O9!+!"!D"$%O=!$!"!G""%OB!!!"!M"(%OC!"!"!M"1%OD!!!"!N"3%OE!!!"!N"7%OF!!!"!N"1%OG!!!"!N"?%OJ!!!"!N"+
%ON!!!"!N"/%OQ!!!"!N"'%OV!!!"!?""%OW!1!"!>"#%Of!!!"!N"!%Og!!!"!E"(%Oh!-!"!A"3%PR!!!"!L"#%Pk!+!"!8"M%Pl!!!"!=#1%Pm!+!"!D#p%Pn!!!"!<#o
%Po!+!"!D$7%Pp!)!$!1#u%Ps!(!"!G$l%Pt!2!"!(#B%Pu!"!"!D"6%Py!#!"!B"#%Pz!'!"!D$Q%P{!'!"!E"R%Q!!+!"!=#_%Q%!3!"!:#9%Q&!!!3!8"'%Q'!.!"!A"u
%Q)!*!"!A#G%Q,!&!"!C$)%Q0!,!"!@"3%Q1!'!"!F#5%Q2!-!"!7"f%Q;!!!"!C"L%Q<!2!"!9#E%Q=!!!"!C#x%Q>!5!"!:#~%Q?!!!"!C$@%Q@!7!"!8$9%QA!"!"!E""
%QC!$!"!@$>%QD!"!"!M"x%QE!-!"!-"P%QJ!'!"!@$f%QK!"!"!C"C%QO!*!"!9#I%QS!!!"!B"}%QT!6!"!7"T%QU!$!"!8#/%QW!&!"!;#V%QZ!)!"!<#p%Q^!,!"!)"6
%Qa!.!"!6"#%Qb!-!"!?#@%Qc!+!"!A"Q%Ql!,!"!8"D%Qm!1!"!>#=%Qn!!!"!C#u%Qo!2!"!=#y%Qp!!!"!C$;%Qq!5!"!:$9%Qr!4!"!-"P%Qt!!!"!F$N%Qu!5!"!("G
%Qy!4!"!6"#%Qz!*!"!B"A%Q{!$!"!D$f%R"!'!"!<#J%R&!"!"!:"h%R'!5!"!:"S%R(!!!"!@#,%R*!$!"!A#V%R,!;!"!("2%R-!&!"!C#w%R1!#!"!@"R%R2!"!"!F#E
%R3!+!"!7"$%R<!+!"!D"C%R=!$!"!9#/%R>!+!"!D#p%R?!!!"!9#n%R@!+!"!D$9%RA!!!"!7#w%RB!(!"!E"8%RD!+!"!@$|%RE!I"f!$!/%RI!<!"!0"+%RJ!#!"!E"O
%RK!(!"!@$Q%RL!*!"!C"%%RP!,!"!9#d%RT!,!"!C#*%RU!!!"!8"'%RV!3!"!8"{%RX!.!"!;#P%R^!*!"!<$/%Rb!+!"!6"b%Rc!#!"!?#D%Rd!#!"!A"4%Rw!"!"!M"(
%R|!!!"!N">%R}!!!"!N"2%R~!!!"!N"9%S!!!!"!N"2%S"!!!"!M"0%S%!!!"!N"9%S&!!!"!N")%S'!!!"!N")%S(!!!"!N")%S)!!!"!N"*%S,!!!"!N"4%S-!!!"!N"0
%S.!!!"!N"4%S/!!!"!N"4%S0!!!"!N"*%S1!!!"!>"&%S3!!!"!N"-%S:!!!"!N"9%S@!)!"!F")%T3!"!"!7"#%TQ!!!"!N"-%TR!!!"!N"(%TS!!!"!N"0%TT!!!"!N"-
%TX!!!"!N"-%Tb!!!"!N"9%Th!!!"!>",%Ti!!!"!N"$%UC!!!"!N"(%UW!!!"!N"$%Ua!$!"!K"*%V#!!!"!N"-%V$!!!"!N".%V%!!!"!N"*%V&!!!"!N"-%V-!!!"!N"'
%V0!!!"!N"%%V6!!!"!A"*%Vv!!!"!N")%W*!!!"!N"/%W-!!!"!L"%%W.!!!"!K""%W/!"!"!M""%W=!+!"!D"$%WF!!!"!M"(%WG!"!"!M"1%WH!!!"!N"3%WI!!!"!N"7
%WJ!!!"!N"1%WK!!!"!N"?%WN!!!"!N"0%WO!!!"!N")%WP!!!"!N")%WQ!!!"!N")%WR!!!"!N";%WU!!!"!@",%WV!!!"!N"4%WW!!!"!N"4%WX!!!"!N"2%WY!!!"!N"4
%WZ!!!"!?""%W^!1!"!>"#%Wf!!!#!N""%Wl!-!"!B"3%XV!!!"!L"#%Xo!+!"!8"j%Xp!!!"!=#5%Xq!+!"!D#n%Xr!!!"!;#l%Xs!+!"!D$=%Xt!%!"!5#|%Xw!(!"!E$d
%Xy!$!"!C"9%X}!%!"!D"%%X~!+!"!@$V%Y!!+!"!;"Q%Y"!%!"!0"9%Y%!/!"!9#X%Y)!2!"!<"C%Y*!!!"!9"9%Y+!.!"!@#(%Y-!*!"!A#K%Y0!%!"!C$!%Y1!!!%!E",
%Y4!-!"!B"4%Y5!(!"!G#8%Y6!0!"!5"f%Y?!!!#!C"h%Y@!3!"!8#I%YA!!!"!C#~%YB!6!"!9$!%YC!"!"!B$:%YD!;!"!4$4%YG!$!"!@$5%YI!.!"!/"M%YN!'!"!C$a
%YO!%!"!D"@%YP!#!"!:",%YS!-!"!6#D%YW!!!"!6"R%YX!8!"!6"S%YY!%!"!8#>%Y^!'!"!:#R%Ya!!!"!D#f%Yb!-!"!,"I%Ye!0!"!5"!%Yf!0!"!?#8%Yg!,!"!C"P
%Yp!,!"!8"h%Yq!1!"!>#B%Yr!!!"!C#{%Ys!3!"!<#{%Yt!!!"!C$6%Yu!5!"!5$3%Yv!2!"!."O%Yx!"!"!E$E%Y}!1!"!="9%Y~!&!"!D"A%Z!!$!"!@$`%Z&!'!"!9#C
%Z*!!!"!<"O%Z+!5!"!9"O%Z,!!!"!@#9%Z.!$!"!A#Q%Z0!7!"!+"G%Z1!'!"!H#l%Z5!&!$!<"M%Z6!!!"!F#A%Z7!*!"!5"!%ZA!)!"!8"D%ZB!7!"!8#4%ZC!!!"!>#*
%ZD!.!"!A#`%ZE!!!"!:"j%ZF!(!"!E"8%ZG!4!"!;"c%ZH!+!"!A%!%ZI!!!"!+""%ZM!<!"!0"+%ZN!#!"!E#`%ZO!%!"!E$Q%ZT!,!"!<#F%ZX!/!"!@#2%ZZ!/!"!?"e
%Z_!+!"!=#G%Zb!(!"!=#l%Zf!+!"!6"N%Zg!!!"!A#D%Zh!#!"!A"4%^"!!!"!M"(%^#!'!"!H"1%^$!!!"!N"3%^%!!!"!N"7%^&!!!"!N"1%^'!!!"!N"?%^*!!!"!N"+
%^+!!!"!N"(%^,!!!"!N"(%^-!!!"!N"(%^.!!!"!N":%^1!!!"!N")%^2!!!"!N"3%^3!!!"!N"3%^4!!!"!N"1%^5!!!"!N"3%^6!!!"!?""%^7!1!"!>"#%^?!!!"!N"!
%^E!-!"!B"2%_2!!!"!L"#%_W!!!"!N",%_X!!!"!N".%_Y!!!"!N")%_Z!!!"!N"+%_d!!!"!N"&%_g!!!"!N"$%_m!!!"!A")%`L!!!"!N"(%`a!!!"!N"/%`d!!!"!L"%
%`e!!!"!K""%`q!!!$!:"2%a%!!!"!N"4%a&!!!"!N"2%a'!!!"!N"9%a(!!!"!N"2%a)!!!"!M"0%a,!!!"!N"8%a-!!!"!N"(%a.!!!"!N"(%a/!!!"!N"(%a0!!!"!N"*
%a3!!!"!N"3%a4!!!"!N"/%a5!!!"!N"3%a6!!!"!N"3%a7!!!"!N")%a8!!!"!>"&%a:!!!"!N"*%aA!!!"!N"7%aG!)!"!F"'%b`!!!"!N",%ba!!!"!N"(%bb!!!"!N"0
%bc!!!"!N"+%bg!!!"!N"*%bn!!!"!N"7%bt!!!"!>"+%bu!!!"!N""%cf!!!"!N"$%cm!(!"!G"*%dX!6!"!9"A%dY!!!"!@#:%dZ!.!"!A#)%d^!!!"!C#p%d_!0!"!?#!
%d`!4!"!-"P%da!4!"!9"d%db!!!"!N$R%dd!(!"!G"&%dg!4!"!6"#%dh!*!"!B"A%di!#!"!E$f%dn!%!"!>#'%dr!#!"!>"q%dt!!!"!C"L%dv!!!"!F#2%dy!'!"!D#j
%d}!!!"!B"P%d~!"!"!G#F%e!!+!"!7"$%e/!!!"!8"6%e0!.!"!A#B%e1!!!"!@#(%e2!+!"!D#b%e3!!!"!>"v%e5!"!"!9#(%e6!!!"!N$p%e7!,!"!/""%e8!!!&!F":
%e<!#!"!L#_%e=!'!"!E$S%e?!!!"!B"V%eB!,!"!>#<%eC!=!"!1"-%eF!.!"!>#4%eH!+!"!D"U%eJ!(!"!F#8%eM!$!"!D#j%eQ!,!"!B":%eR!&!"!G#5%eS!-!"!7"f
%ed!.!"!8"9%ee!!!"!7#I%ef!0!"!?#-%eg!!!"!@#y%eh!4!"!;#!%ei!"!"!E""%ej!!!"!:#,%ek!#!"!A$B%em!-!"!."X%eq!'!"!E#x%er!%!"!J$f%et!&!"!<"9
%ew!'!"!=#!%ex!-!t!;"1%e{!!!"!?"z%e|!4!"!8"!%e}!!!"!?"N%f!!'!"!=#+%f$!*!"!=#f%f%!,!"!)"6%f(!.!"!6"K%f)!-!"!A#@%f*!+!"!A"Q%f8!(!"!A$@
%f=!%!"!A"R%f?!!!"!N#H%fA!(!"!F"%%fD!!!"!M#M%fI!"!"!M#H%fJ!!!"!K#T%fM!'!"!H#-%fN!!!"!N#^%fO!!!"!N$%%fR!!!"!J#Q%fS!!!"!N$B%fT!!!"!G%N
%fU!:!"!5"5%fW!!!"!H&+%fY!%!"!?&*%fZ!(!"!G#R%f^!!!"!M$:%f`!&!"!I#?%fa!!!"!K#O%fc!'!"!H#&%fd!!!"!K#O%fg!!!"!N#O%fh!)!"!=$c%fi!6!"!5#B
%fj!!!"!A%.%fk!(!"!A#U%fm!!!"!G#!%fo!!!"!G"K%fq!%!"!C""%gS!0!/":"$%gT!2!/":"$%gU!2!;"I!}%gV!!!:"I!~%gr!$!<"#$%%gs!$!<"#$4%gv!8!!!g"-
%gx!8!!!g"-%gy!8!!!g"-%gz!8!!!g"-%g{!8!!!g"-%g|!8!!!g"-%g}!8!!!g"-%g~!8!!!g"-%h!!8!!!g"-%h"!8!!!g"-%h#!8!!!g"-%h$!!!!!g"-%h&!!!!!g"-
%h'!!!!!g"-%h(!!!!!g"-%h)!!!!!g"-%h*!!!!!g"-%h+!!!!!g"-%h,!!!!!g"-%h-!!!!!g"-%h.!!!!!g"-%h/!!!!!g"-%iX!!!!!M"/%iY!!!!!M"/%k0!!!"!M"0
%k1!!!"!<"0%k2!2!"!<"0%k4!!!"!<"0%k5!2!"!<"0%k6!!!"!<"0%k7!2!"!<"0%k8!!!"!<"0%k9!2!"!<"0%kB!!!"!M"0%kC!2!"!<"0%kE!!!"!<"0%kW!!!$!;"-
%kX!3!#!;"-%kY!!!$!;"-%kZ!!!!!;")%k^!!!"!;"-%k_!9!#!;"-%k`!!!#!;"-%ka!!!$!;")%kb!5!#!;"-%kc!;!"!;")%kd!3!#!;"-%ke!!!$!;"-%kf!5!$!;"-
%kg!!!#!;"-%kh!3!$!;"-%ki!$!$!;")%l:!!!"!M"0%l;!!!"!<"0%l<!2!"!<"/%l>!!!"!<"0%l?!2!"!<"/%l@!!!"!M"0%lA!!!"!M"/%lB!!!"!<"0%lC!2!"!<"/
%lL!!!"!M"0%lM!2!"!<"0%lO!!!"!<"0%ld!!!#!;".%le!3!"!;".%lf!!!#!;".%lg!!!!!;")%lh!!!!!;".%li!9!"!;".%lj!!!"!;".%lk!!!$!;")%ll!5!"!;".
%lm!;!"!;")%ln!3!"!;".%lo!!!#!;".%lp!5!#!;".%lq!!!"!;".%lr!3!#!;".%ls!$!$!<")%mH!!!"!M"0%mI!!!"!<"0%mJ!2!"!<"/%mL!2!"!<"0%mN!!!"!<"0
%mP!!!"!M"0%mQ!2!"!<"0%mR!!!"!<"0%n:!!!!"M"@%p#!!!"!N"&%pQ!!!!!K"2%pW!#!!!J"4%pZ!!!!!K"2%p^!!!!!K"2%p_!!!!!K"2%p`!#!!!J"4%pa!#!!!J"4
%pb!#!!!J"4%pd!.!)!?""%pe!"!)!?""%ph!*!"!E"G%pq!&!"!E"/%p}!*!"!E"G%p~!*!"!E"G%q!!*!"!E"G%q"!*!"!E"G%q#!*!"!E"G%q$!*!"!E"G%q%!*!"!E"G
%q=!&!!":#Z%q>!,!+!T"n%q?!&!!":#Z%q@!&!!":#Z%qA!&!!":#Z%qB!&!!":#Z%qC!,!+!T"n%qD!,!+!T"n%qE!,!+!T"n%qF!,!+!T"n%qM!'!"!G":%qN!!!!!R":
%qO!!!!!V":%qP!!!!!T":%qQ!!!!!I":%qR!#!!!E";%qS!'!!!>";%qT!'!!!>";%qU!$!!!D";%qV!*!"!D":%qW!$!!!R":%qX!$!!!V":%qY!$!!!T":%qZ!%!!!I":
%q^!'!!!E";%q_!*!!!>";%q`!*!!!>";%qa!'!!!D";%qj!+!!!I"&%qk!!!!!I"&%r/!!!"!z"3%r<!)!!!<"H%r>!+!!!<"H%s.!!!%!R"!%s/!!!$!R""%s2!!!%!R"!
%s3!!!$!R""%s9!"!%!R"!%s:!"!$!R""%s=!"!%!R"!%s>!"!$!R""%s^!#!#!y";%s_!$!#!y";%sb!!!'"D#b%sc!!!'"D#b%sf!!!'"D#b%sg!!!'"D#b%sh!!!'"D#b
%si!!!'"D#b%s}!#!-!h"Z%s~!#!,!h"^%t!!#!*!h"`%t"!#!,!h"^%t=!!!!!M"%%t>!!!!!M"%%tA!!!!!M"&%tB!!!!!M"&%t}!/!(!=""%t~!#!(!=""%u!!/!(!=""
%u"!#!(!=""%u#!/!(!=""%u$!#!(!=""%u%!/!(!=""%u&!#!(!=""%u*!G!O""">%u+!%!!"g!~%u~!!!+!K"f%v!!!!%!M"`%v#!!!%!M""%v/!#!+!K"f%v0!!!%!M"`
%v2!!!%!M""%v<!!!6!M#,%v=!!!2!M"~%v>!!!1!M")%v?!!!0!M"8%v@!"!0!L"9%v_!!!*!M"g%v`!!!$!M"_%vb!$!$!J""%vc!!!6!M#,%vd!!!2!M"~%ve!!!1!M")
%vf!!!0!M"8%vg!!!0!L"9%vq!!!$!J""%vs!!!$!M"_%vt!!!*!M"g%wV!(!!!=#"%ws!(!!!D"'%wt!(!$!D"$%wu!(!#!D"%%wv!(!"!D"&%ww!(!"!D"&%wy!#!!!D"'
%wz!#!$!D"$%w{!#!#!D"%%w|!#!"!D"&%w}!#!"!D"&%xW!$!#"5"2%xX!(!""2"2%xY!'!!"5"4%xZ!'!""2".%x^!&!!"4"1%x_!$!#"5"2%x`!(!""2"2%xa!'!!"5"4
%xb!'!""2".%xc!&!!"4"1%xd!$!#"5"2%xe!(!""2"2%xf!'!!"5"4%xg!'!""2".%xh!&!!"4"1%xr!"!F!{"$%xs!#!U!z"&%xt!(!d!u"&%xu!+!d!r"0%y2!*!0!>";
%y3!'!0!>";%y4!*!0!>";%y5!'!0!>";%y6!*!0!>";%y7!'!0!>";%y8!*!0!>";%y9!'!0!>";%z:!!!#!M"!%zD!#!!!{"!%zE!#!!!{"!%zF!#!!!{"!%zG!#!!!{"!
%zH!#!!!{"!%zI!#!!!{"!%zZ!!!!"Z"m%z^!!!!"Z"m%z_!!!!"Z"m%z`!!!!"Z"m%za!!!!"Z"m%zb!!!!"Z"m%zc!!!!"Z"m%zd!!!!"Z"m%ze!!!!"Z"m%zf!!!!!M#L
%zg!!!!!M#7%zh!!!!!M"r%zz!#!!!K"(%z}!!!!!M#c%z~!!!!"q"r%{!!!!!"q"r%{"!!!!"q"r%{#!!!!"q"r%{$!!!!"q"r%{%!!!!"q"r%{&!!!!"q"r%{'!!!!"q"r
%{(!!!!"q"r%{)!!!!"q"r%{*!!!!"q"r%{+!!!!"q"r%{C!!!#!M""%{v!#!(!=""%{w!/!(!=""%{x!#!(!=""%{y!/!(!=""%{z!#!(!=""%{{!/!(!=""%{|!#!(!=""
%{}!/!(!=""%|:!!!!!^"(%|f!6!!"1"W%|g!6!!"0"X%|h!6!!"0"Y%|i!6!!"0"Z%|j!6!!"2"^%|k!6!!"3"^%|l!6!!"0"_%|m!6!!"0"`%|n!6!!"1"U%|o!6!!"1"V
%|p!#!!"1"W%|q!$!!"0"X%|r!$!!"0"Y%|s!$!!"0"Z%|t!"!!"2"^%|u!!!!"3"^%|v!$!!"0"_%|w!$!!"0"`%|x!#!!"1"U%|y!#!!"1"V%}6!%!"!>"4%~1!#!""E!A
%~:!*!+!u"(%~;!&!,!{"'%~<!%!-!~"&%~=!%!0!~"#%~>!&!2!}"!%~@!,!1!p""%~A!1!-!m"&%~B!2!*!n")%~C!2!)!m"*%~D!.!(!p"+%~E!,!(!o"+%~F!,!)!o"*
%~G!-!+!n"(%~H!0!,!k"'%~I!.!)!p"*%~J!(!%!y".%~K!'!%!}".%~L!&!$"!"/%~M!)!$!y"/%~N!,!%!q".%~O!*!&!p"-%~P!+!'!o",%~Q!.!*!l")%~R!1!/!l"$
%~S!2!1!m""%~T!2!0!n"#%~U!2!-!m"&%~V!.!,!m"'%~W!!!!"6"B%~X!!!!"6(0%~Y!!!!"6"B%~Z!!!!"6"B%~^!!!!"6"B%~_!!!!"6"B&!F!-!$!@"&&!G!"!$!?"&
&!s!9!!".".&!t!#!!!u""&!u!.!!!v""&!v!$!!!h"!&"K!#!(!=""&"L!/!(!=""&"M!#!(!=""&"N!/!(!=""&"O!#!(!=""&"P!/!(!=""&"Q!#!(!=""&"R!/!(!=""
&"b!$!"!a"$&#^!%!!!M"(&#`!%!!!M"(&#a!%!!!M"(&#b!%!!!M"(&#c!%!"!M"(&#e!!!!!M"(&#g!!!!!M"(&#h!!!!!M"(&#i!!!!!M"(&#j!!!!!M"(&#w!#!!"0"/
&#x!!!#"0",&$/!"!!!A")&$0!,!!!A")&$1!"!!!A")&$2!,!!!A")&$3!"!!!A")&$4!,!!!A")&$5!"!!!A")&$6!,!!!A")&$7!"!!!A")&$8!,!!!A")&$9!"!!!A")
&$:!,!!!A")&$G!"!!!A")&$H!,!!!A")&$J!$!&!h"!&$K!$!!!h"&&$L!$!#!h"$&$M!$!#!h"$&$N!$!$!h"#&$S!"!(!k"+&$T!"!+!j")&&/!)!!!n"'&&n!%!!"%"`
&&o!%!!"%"`&&p!%!!"%"`&&q!%!!"%"`&&r!%!!"%"`&&t!!!!!M"E&&u!%!!!I"5&&v!<!!"%"`&&w!<!!"%"`&&x!<!!"%"`&&y!<!!"%"`&&z!<!!"%"`&&|!!!!!M"E
&&}!!!!!I"5&'E!$!!!o"&&'F!&!!!k"+&'G!!!!!k"+&'H!!!!!o"&&(s!/!(!=""&(t!#!(!=""&(u!/!(!=""&(v!#!(!=""&(w!/!(!=""&(x!#!(!=""&(y!/!(!=""
&(z!#!(!=""&).!#!$!d""&)8!(!$!Q""&)Y!!!!!:")&)Z!4!!!:")&)^!!!!"B#!&)_!!!!"B#!&)`!!!!"B#!&)a!!!!"B#!&)b!!!!"B#!&)c!!!!"B#!&)d!!!!"B#!
&)e!!!!"B#!&)f!!!!"B#!&)g!!!!"B#!&)h!!!!"B#!&)~!)!!!@"*&*!!&!!!@")&*,!!!!!M"%&*-!!!!!M""&*/!!!!!M"!&*0!'!!!f"*&*1!'!!!f"*&*2!'!!!f"*
&*3!'!!!f"*&*4!'!!!f"*&*5!'!!!f"*&*6!!!!!M"%&*7!!!!!M""&*9!!!!!M"!&*:!!!!!f"*&*;!!!!!f"*&*<!!!!!f"*&*=!!!!!f"*&*>!!!!!f"*&*?!!!!!f"*
&*l!!!"!U"/&*m!!!"!U"/&*n!!!"!U"/&*o!!!"!U"/&*p!!!"!U"/&*q!!!"!U"/&*r!!!"!U"/&*s!!!"!U"/&*t!!!"!U"/&*u!!!"!U"/&*v!!!"!U"/&*w!!!"!U"/
&*x!!!"!U"/&*y!!!"!U"/&*z!!!"!U"/&*{!!!"!U"/&+$!!!!!M"3&+%!*!!!D"0&+&!!!!!D"B&+'!!!"!M"A&+1!!!!!M"K&+2!!!!!M"K&,5!"!!!K".&,6!"!!!K".
&,7!"!!!K".&,8!"!!!K".&,9!"!!!K".&,:!"!!!K".&,;!"!!!K".&,<!"!!!K".&,=!"!!!K".&,>!"!!!K".&,?!"!!!K".&,@!"!!!K".&,A!"!!!K".&,B!"!!!K".
&,C!"!!!K".&,D!"!!!K".&,E!"!!!K".&,F!"!!!K".&,G!"!!!K".&,H!"!!!K".&-"!!!!!M"'&-#!!!"!M"$&-$!(!""""d&-%!8!!!t"k&-&!)!!";"b&-b!#!!"H"I
&-c!'!!"V"I&-d!!!!"U"p&-e!"!!"Q#6&-f!!!!"P#5&-g!!!!"m"z&.!!*!!"&"A&."!"!!"?"P&.#!3!!"+"@&.$!"!""B"S&.%!%!"">"R&.&!$!!"m"<&.'!"!""H"=
&.(!!!!"L"D&.)!!!!"M"K&.-!'!!"0"$&..!3!+!v"7&./!%!#"8"N&.0!8!%!y"4&.1!(!%"8"N&.2!1!%"("E&.3!,!("X"-&.4!2!+!}"(&.5!)!&";"H&.6!1!,"2"8
&.;!0!&!{"<&.<!#!$"="C&.=!6!&"'"+&.>!#!$"A"P&.?!+!""5"P&.@!%!%"l"3&.A!'!$"5"3&.B!'!#"D"@&.C!+!'":"4&.H!!!!!?"#&.I!/!!!?"#&.L!!!!!<""
&.M!2!!!<""&.V!!!!!@"!&.W!.!!!@"!&/^!(!!"/"8&/_!*!!"0"F&/`!!!!!N#8&/a!!!!!N#8&/b!!!!!N#y&/c!!!!!N%(&/d!!!!!N%3&/e!!!!!N$y&/f!!!!!N$h
&/g!!!!!N$*&/h!!!!!B"S&/k!'!!"3"~&/l!#!!"6"|&/u!H!"!N"r&/v!5!N!b"A&/w!3!1!v"1&/x!%!)"<"k&/y!?!*!o"e&/z!(!("<"k&/{!@!!!b"a&/|!<!,"+"2
&/}!,!""%"h&/~!/!'"?"Y&0!!3!."0"J&0"!&!!"6"y&0#!7!"!i"p&0$!!!!">"w&0%!+!T!~">&0;!&!3!D"'&0<!&!)!D"1&0=!&!#!D"7&0>!&!"!D"8&0?!&!!!D"9
&0@!&!!!D"9&0A!&!!!D"9&0B!&!!!D"9&0I!&!!!R".&0K!!!!!R".&0N!!!!!^":&0O!!!!!^":&0P!!!!!^":&0Q!!!"!^"9&0V!(!!!B"#&0W!(!!!B"#&0X!(!!!B"#
&0Y!(!!!B"#&0Z!&!!!B"#&0^!&!!!B"#&0_!&!!!B"#&0`!&!!!B"#&1=!#!(!U#1&1>!#!'!V#2&1?!#!(!W#1&1@!#!(!V#1&1A!#!'!W#2&1B!#!&!V#2&1C!C!(!U#1
&1D!B!'!V#2&1E!A!(!W#1&1F!B!(!V#1&1G!A!'!W#2&1H!B!&!V#2&1`!!!!!p"(&2y!$!&!`"/&2z!$!%!`"0&2{!$!$!`"1&2|!$!#!`"2&2}!$!"!`"3&2~!$!#!`"2
&3!!$!$!`"1&3"!$!%!`"0&3#!"!&!`"/&3$!"!%!`"0&3%!"!$!`"1&3&!"!#!`"2&3'!#!"!`"3&3(!"!#!`"2&3)!"!$!`"1&3*!"!%!`"0&3+!*!!!Z"$&3,!$!&!`"/
&3-!!!!!Z"$&3.!"!&!`"/&3c!%!!!8"$&3d!&!!!7"$&3e!&!!!7"$&3f!&!!!7"$&3g!2!!!8"$&3h!2!!!7"$&3i!2!!!7"$&3j!2!!!7"$&45!!!!!|"4&4<!!!!!|"1
&4P!!!!"%""&4Z!!!!""".&4h!#!!"&!~&5$!!!!!w"'&50!+!!!3"8&5F!!!!!Q"E&5G!"!!!K"/&5H!!!!!Q"E&5I!"!!!K"/&5J!!!!!Q"E&5K!"!!!K"/&5L!!!!!Q"E
&5M!"!!!K"/&5N!!!!!Q"E&5O!"!!!K"/&5P!!!!!Q"E&5Q!"!!!K"/&5R!!!!!Q"E&5S!"!!!K"/&5T!!!!!Q"E&5U!"!!!K"/&5|!$!!"g"j&5}!!!!!|$L&5~!!!!!M#H
&6!!!!"!M#6&6&!$!!"g"j&6'!!!!!|$L&6(!!!!!M#H&6)!!!"!M#)&6.!!!!"y"j&6/!!!!!|$L&60!!!!!M"s&61!!!4!M#6&66!!!!"y"j&67!!!!!|#S&68!!!"!M"A
&69!!!"!M"C&6:!A!!"#"<&6<!"!!"#"<&6?!A!!"#"<&6A!"!!"#"<&6D!A!!"#"<&6F!"!!"#"<&6I!A!%"*"9&6K!!!%"+"9&6e!%!!!O"=&6f!%!!!O"G&6g!(!!!L"1
&6h!!!!!S"1&6i!!!!!L"1&6j!!!!!O"G&6k!!!!!O"=&6l!!!!!S"=&6t!!!!!S"A&6u!+!!!>">&6v!+!!!>">&6z!!!!!M"1&6{!!!!!<"1&6|!2!"!<"/&7$!!!!!M"1
&7%!!!!!M"6&7&!!!!!M"3&7'!!!!!M":&7(!!!!!M":&7)!!!!!K"6&7*!!!!!M">&7+!!!!!J":&7M!'!!!M#c&7N!"!!!X#c&7O!!!!!Y"e&7S!#!!!J"*&7T!"!!!J"*
&7Y!"!!!V"9&7Z!"!!!V"9&7_!#!!!j"=&7`!!!!!j"=&7s!!!!!Y"1&7t!A!!!W"1&7u!!!!!Y"1&7v!A!!!W"1&7w!!!!!Y"1&7x!A!!!W"1&7y!!!!!Y"1&7z!A!!!W"1
&7{!!!!!Y"1&7|!A!!!W"1&7}!$!!"5"&&8#!!!!"R">&8$!!!!"4"#&8%!$!!"#!j&8&!!!!"$!h&8_!"!!!i"-&8`!!!!!l"%&8e!+!!!O"!&8g!!!!!O"!&9!!>!!!C"1
&9"!>!!!B"1&9#!>!!!A"1&9$!>!!!A"1&9%!>!!!B"1&9&!>!!!C"1&9'!!!!!C"1&9(!"!!!B"1&9)!#!!!A"1&9*!#!!!A"1&9+!"!!!B"1&9,!!!!!C"1&9>!>!!!C"1
&9?!>!!!B"1&9@!>!!!A"1&9A!>!!!A"1&9B!>!!!B"1&9C!>!!!C"1&9D!!!!!C"1&9E!"!!!B"1&9F!#!!!A"1&9G!#!!!A"1&9H!"!!!B"1&9I!!!!!C"1&9^!>!!!C"1
&9_!>!!!B"1&9`!>!!!A"1&9a!>!!!A"1&9b!>!!!B"1&9c!>!!!C"1&9d!!!!!C"1&9e!"!!!B"1&9f!#!!!A"1&9g!#!!!A"1&9h!"!!!B"1&9i!!!!!C"1&9{!>!!!C"1
&9|!>!!!B"1&9}!>!!!A"1&9~!>!!!A"1&:!!>!!!B"1&:"!>!!!C"1&:#!!!!!C"1&:$!"!!!B"1&:%!#!!!A"1&:&!#!!!A"1&:'!"!!!B"1&:(!!!!!C"1&::!>!!!C"1
&:;!>!!!B"1&:<!>!!!A"1&:=!>!!!A"1&:>!>!!!B"1&:?!>!!!C"1&:@!!!!!C"1&:A!"!!!B"1&:B!#!!!A"1&:C!#!!!A"1&:D!"!!!B"1&:E!!!!!C"1&:W!>!!!C"1
&:X!>!!!B"1&:Y!>!!!A"1&:Z!>!!!A"1&:^!>!!!B"1&:_!>!!!C"1&:`!!!!!C"1&:a!"!!!B"1&:b!#!!!A"1&:c!#!!!A"1&:d!"!!!B"1&:e!!!!!C"1&:w!>!!!C"1
&:x!>!!!B"1&:y!>!!!A"1&:z!>!!!A"1&:{!>!!!B"1&:|!>!!!C"1&:}!!!!!C"1&:~!"!!!B"1&;!!#!!!A"1&;"!#!!!A"1&;#!"!!!B"1&;$!!!!!C"1&;6!>!!!C"1
&;7!>!!!B"1&;8!>!!!A"1&;9!>!!!A"1&;:!>!!!B"1&;;!>!!!C"1&;<!!!!!C"1&;=!"!!!B"1&;>!#!!!A"1&;?!#!!!A"1&;@!"!!!B"1&;A!!!!!C"1&;S!>!!!C"1
&;T!>!!!B"1&;U!>!!!A"1&;V!>!!!A"1&;W!>!!!B"1&;X!>!!!C"1&;Y!!!!!C"1&;Z!"!!!B"1&;^!#!!!A"1&;_!#!!!A"1&;`!"!!!B"1&;a!!!!!C"1&;s!>!!!C"1
&;t!>!!!B"1&;u!>!!!A"1&;v!>!!!A"1&;w!>!!!B"1&;x!>!!!C"1&;y!!!!!C"1&;z!"!!!B"1&;{!#!!!A"1&;|!#!!!A"1&;}!"!!!B"1&;~!!!!!C"1&<2!>!!!C"1
&<3!>!!!B"1&<4!>!!!A"1&<5!>!!!A"1&<6!>!!!B"1&<7!>!!!C"1&<8!!!!!C"1&<9!"!!!B"1&<:!#!!!A"1&<;!#!!!A"1&<<!"!!!B"1&<=!!!!!C"1&<O!>!!!C"1
&<P!>!!!B"1&<Q!>!!!A"1&<R!>!!!A"1&<S!>!!!B"1&<T!>!!!C"1&<U!!!!!C"1&<V!"!!!B"1&<W!#!!!A"1&<X!#!!!A"1&<Y!"!!!B"1&<Z!!!!!C"1&<v!>!!!C"1
&<w!>!!!B"1&<x!>!!!A"1&<y!>!!!A"1&<z!>!!!B"1&<{!>!!!C"1&<|!!!!!C"1&<}!"!!!B"1&<~!#!!!A"1&=!!#!!!A"1&="!"!!!B"1&=#!!!!!C"1&=$!)!!!=")
&=%!(!!!@")&=&!,!!!>")&='!1!!!-")&=(!&!!!>")&=)!&!!!@")&=*!)!!!=")&=+!1!!!-")&=d!>!!!C"1&=e!>!!!B"1&=f!>!!!A"1&=g!>!!!A"1&=h!>!!!B"1
&=i!>!!!C"1&=j!!!!!C"1&=k!"!!!B"1&=l!#!!!A"1&=m!#!!!A"1&=n!"!!!B"1&=o!!!!!C"1&>#!>!!!C"1&>$!>!!!B"1&>%!>!!!A"1&>&!>!!!A"1&>'!>!!!B"1
&>(!>!!!C"1&>)!!!!!C"1&>*!"!!!B"1&>+!#!!!A"1&>,!#!!!A"1&>-!"!!!B"1&>.!!!!!C"1&>@!>!!!C"1&>A!>!!!B"1&>B!>!!!A"1&>C!>!!!A"1&>D!>!!!B"1
&>E!>!!!C"1&>F!!!!!C"1&>G!"!!!B"1&>H!#!!!A"1&>I!#!!!A"1&>J!"!!!B"1&>K!!!!!C"1&?'!!!!!P"<&?(!)!!!<"5&?)!-!!!5"9&?.!!!!!T"(&?/!(!!!T"(
&?E!!!!!M"!&?H!&!!!H"$&?S!!!!"J"J&?T!!!!"J"J&?U!!!!"J"J&?V!!!!"J"J&?e!!!!!H"$&?h!!!!!M"!&?u!!!!"J"J&?v!!!!"J"J&?w!!!!"J"J&?x!!!!"J"J
&@T!7!!"/"2&@d!7!!"/"2&@q!&!!"/"2&@~!&!!"/"2&A3!!!!"y"y&AF!!!!"y"y&AZ!+!!"o"x&Aq!!!!"o"x&Av!B!""F"&&Aw!"!""F"&&Ba!%!!!k"f&Bb!(!!!c"Y
&Bc!&!!!f"(&Bd!(!!!_"<&Be!%!!!_"B&Bf!%!!!k"f&Bg!%!!!k"f&Bh!%!!!k"f&Bi!(!!!c"Y&Bj!(!!!c"Y&Bk!(!!!c"Y&Bl!&!!!f"(&Bm!&!!!f"(&Bn!&!!!f"(
&Bo!(!!!_"<&Bp!(!!!_"<&Bq!(!!!_"<&Br!%!!!_"B&Bs!%!!!_"B&Bt!%!!!_"B&Bu!!!!!o"f&Bv!!!!!l"Y&Bw!!!!!n")&Bx!!!!!f"<&By!"!!!i"B&C2!"!!"&"y
&CY!"!!!4"*&CZ!"!!!4"*&C^!#!"!4"%&C_!#!"!4"%&C`!#!"!8"+&Ca!#!"!8"+&Cn!3!!!;"6&Co!3!!!;"6&Cp!1!!!="6&Cq!1!!!="6&Cr!3!!!;"6&Cs!)!!!E"6
&Ct!!!!!;"6&Cu!!!!!;"6&Cv!!!!!="6&Cw!!!!!="6&Cx!!!!!;"6&Cy!!!!!E"6&Cz!!!!!M"6&C{!0!!!/"'&C|!3!!!;"6&C}!3!!!;"6&C~!1!!!="6&D!!1!!!="6
&D"!3!!!;"6&D#!2!!!<"6&D$!!!!!;"6&D%!!!!!;"6&D&!!!!!="6&D'!!!!!="6&D(!!!!!;"6&D)!!!!!;"6&D*!!!!!U"7&E*!!!!!M"D&E.!!!!!M"e&E0!!!!!8"P
&E1!!!!!7"G&E2!!!!!2"P&E3!!!!!A"M&Et!0!!!>"(&Eu!!!!!>"(&Ev!0!!!>"(&Ew!!!!!>"(&Ex!0!!!>"(&Ey!!!!!>"(&Ez!0!!!>"(&E{!!!!!>"(&E|!0!!!>"(
&E}!!!!!>"(&E~!0!!!>"(&F!!!!!!>"(&F"!0!!!>"(&F#!!!!!>"(&F$!0!!!>"(&F%!!!!!>"(&F&!0!!!>"(&F'!!!!!>"(&F(!0!!!>"(&F)!!!!!>"(&F*!0!!!>"(
&F+!!!!!>"(&F,!0!!!>"(&F-!!!!!>"(&F.!0!!!>"(&F/!!!!!>"(&F0!0!!!>"(&F1!!!!!>"(&F2!0!!!>"(&F3!!!!!>"(&F4!8!$!6"+&F5!6!"!8"-&F6!6!"!8"-
&F7!6!"!6"*&F8!!!$!6"+&F9!!!"!8"-&F:!!!"!8"-&F;!#!"!6"*&F<!0!!!>"(&F=!!!!!>"(&F>!0!!!>"(&F?!!!!!>"(&F@!0!!!>"(&FA!!!!!>"(&FC!0!!!>"(
&FD!!!!!>"(&FE!0!!!>"(&FF!!!!!>"(&FI!>!!!C"1&FJ!>!!!B"1&FK!>!!!A"1&FL!>!!!A"1&FM!>!!!B"1&FN!>!!!C"1&FO!!!!!C"1&FP!"!!!B"1&FQ!#!!!A"1
&FR!#!!!A"1&FS!"!!!B"1&FT!!!!!C"1&Fa!!!!!M"2&Fb!!!!!M"3&Fc!"!!!K"'&Fd!!!!!M"*&Fg!!!!!M"2&Fh!"!!!L"3&Fi!"!!!K"'&Fj!!!!!M"*&Fv!!!#"4"1
&Fw!!!#"4"1&Fx!!!#"4"1&Fy!!!#"4"1&Fz!!!#"4"1&F{!!!#"4"1&F|!!!#"4"1&F}!!!#"4"1&F~!!!#"4"1&G!!!!#"4"1&G2!$!!"r"f&G3!$!!"r"f&G4!$!!"r"f
&G5!$!!"r"f&G6!$!!"r"f&G7!$!!"r"f&G8!$!!"r"f&G9!$!!"r"f&G:!$!!"r"f&G;!$!!"r"f&GO!!!!"k"}&GP!!!!"k"}&GQ!!!!"k"}&GR!!!!"k"}&GS!!!!"k"}
&GT!!!!"k"}&GU!!!!"k"}&GV!!!!"k"}&GW!!!!"k"}&GX!!!!"k"}&GZ!P!!!{".&G^!P!!!{".&G_!P!!!{".&G`!P!!!{".&Ga!P!!!{".&Gb!P!!!{".&Gc!P!!!{".
&Gd!P!!!{".&Ge!P!!!{".&Gf!P!!!{".&Gg!P!!!{".&Gh!P!!!{".&Gi!P!!!{".&Gj!P!!!{".&Gk!P!!!{".&Gl!P!!!{".&Gm!!!!!{".&Gn!!!!!{".&Go!!!!!{".
&Gp!!!!!{".&Gq!!!!!{".&Gr!!!!!{".&Gs!!!!!{".&Gt!!!!!{".&Gu!!!!!{".&Gv!!!!!{".&Gw!!!!!{".&Gx!!!!!{".&Gy!!!!!{".&Gz!!!!!{".&G{!!!!!{".
&G|!!!!!{".&H&!!!!!M"?&H'!!!!!M"?&H(!!!'!U"9&H)!!!'!U"9&H*!$!.!G"4&H+!$!"!G"@&H,!$!%!G"=&H-!$!$!G">&H.!$!"!G"@&H/!$!$!G">&H0!$!"!G"@
&H1!$!&!G"<&H2!$!$!G">&H3!$!"!G"@&H4!$!!!G"A&H5!$!.!G"4&H6!$!"!G"@&H7!$!%!G"=&H8!$!$!G">&H9!$!"!G"@&H:!$!$!G">&H;!$!"!G"@&H<!$!&!G"<
&H=!$!$!G">&H>!$!"!G"@&H?!$!!!G"A&HX!!!!!E"1&HY!!!!!E"1&HZ!!!!!E"1&H^!!!!!E"1&He!!!!"$"'&Hf!!!!"!!{&Hg!!!!"$"'&Hh!$!!"!!{&Hl!!!!!p",
&Hm!>!!!C"1&Hn!>!!!B"1&Ho!>!!!A"1&Hp!>!!!A"1&Hq!>!!!B"1&Hr!>!!!C"1&Hs!!!!!C"1&Ht!"!!!B"1&Hu!#!!!A"1&Hv!#!!!A"1&Hw!"!!!B"1&Hx!!!!!C"1
&Hy!>!!!C"1&Hz!>!!!B"1&H{!>!!!A"1&H|!>!!!A"1&H}!>!!!B"1&H~!>!!!C"1&I!!!!!!C"1&I"!"!!!B"1&I#!#!!!A"1&I$!#!!!A"1&I%!"!!!B"1&I&!!!!!C"1
&I'!>!!!C"1&I(!>!!!B"1&I)!>!!!A"1&I*!>!!!A"1&I+!>!!!B"1&I,!>!!!C"1&I-!!!!!C"1&I.!"!!!B"1&I/!#!!!A"1&I0!#!!!A"1&I1!"!!!B"1&I2!!!!!C"1
&I:!!!!!l"$&I;!!!#!l""&I<!!!"!l"#&I=!!!!!l"$&I?!!!!!A"B&I@!!!!!B"'&IA!-!!!A"B&IB!,!!!B"'&IC!!!!!A"6&ID!-!!!A"5&IK!.!!!@"#&IN!!!!!@"#
&Ig!!!!!K"5&Iq!#!!!K"5&Is!!!!!J"4&I}!#!!!K"4&J$"*!!!>!K&J%">!=!:!<&J&"H!T!J!I&J'"J!V!F!E&J("M!V!B!@&J)"L!V!D!C&J*"G!R!J!M&J+"H!T!E!G
&J,"J!V!A!A&J-"I!U!C!F&J."J!Y!>!A&J/"M!W!;!=&J0"N!T!=!?&J1"M!U!;!>&J2"M!V!A!<&J3"M!T!=!>&J4"P!R!7!A&J5"P!S!8!@&LC!!!!!f";&LD!5!!!f";
&LG!#!I!I"V&LH!"!!!J#3&LI!"!!!J#2&LJ!"!#!J#E&LK!"!!!J"W&LL!"!!!J"f&LM!"!!!J"x&LN!"!!!J#4&Lm!%"B!G!:&Ln!%"@!G!<&Lo!%":!G!B&Lp!%"0!G!L
&Ls!%!T!G"(&Lt!%!H!G"4&Lu!%!D!G"8&Lv!%!>!G">&Lw!%!;!G"A&Lx!#!9!I"C&Ly!#!2!K"J&Lz!%!>!H">&L{!%!5!I"G&L|!%!-!I"O&L}!#!'!I"U&L~!#!$!I"X
&M!!$!"!H"Z&Mn!!!!!V"C&Mo!!!!!V"C&Mp!!!!!V"C&Mq!!!!!V"C&Mr!!!!!V"C&Ms!!!!!V"C&Mt!5!!!9"<&Mu!!!!!M"/&Mw!"!!!V"C&Mx!"!!!V"C&My!"!!!V"C
&Mz!"!!!V"C&M{!"!!!V"C&M|!"!!!V"C&M~!!!!!M"/&N!!!!!!9"<&N$!!!!"E#O&N1!"!"!6#4&N2!8!"!6#4&N3!"!"!6#4&N4!8!"!6#4&N7!>!!!C"1&N8!>!!!B"1
&N9!>!!!A"1&N:!>!!!A"1&N;!>!!!B"1&N<!>!!!C"1&N=!!!!!C"1&N>!"!!!B"1&N?!#!!!A"1&N@!#!!!A"1&NA!"!!!B"1&NB!!!!!C"1&NO!"!#"-"^&NP!$!#"*"`
&NQ!$!#"("`&NR!#!#"+"_&NS!"!#"/"^&NT!"!#"/"Y&NU!"!#"/"X&NV!"!#"/"X&NW!"!#"-"^&NX!$!#"*"`&NY!$!#"("`&NZ!#!#"+"_&N^!"!#"/"^&N_!"!#"/"Y
&N`!"!#"/"X&Na!"!#"/"X&Nb!)!&!~"a&O!!%!!!Z"$&O"!%!!!Z"$&O#!%!!!Z"$&O$!%!!!Z"$&O%!%!!!Z"$&O&!%!!!Z"$&O'!%!!!W""&O(!%!!!W""&O)!%!!!W""
&O*!%!!!W""&O+!%!!!W""&O,!%!!!W""&O.!&!0!B""&O/!&!*!B"(&O0!&!&!B",&O1!&!#!B"/&O2!&!"!B"0&PS!!!!!9#.&PT!!!!!9#.&PU!!!!!9#.&PV!!!!!9#.
&Pc!E!!!w"N&Pd!"!!!w"N&Pm!.!#!@"#&Pp!!!#!@"#&Q*!2!!!g"4&Q+!!!!!h"4&QC!!!!!9#+&QD!5!!!9#+&QG!.!!!4"(&QH!.!!!4"(&R"!!!!"-"V&R#!!!!"-"V
&R$!!!!"-"V&R%!!!!"-"V&R&!!!!"-"V&R'!!!!"-"V&R(!!!!"-"V&R)!!!!"-"V&R*!!!!"-"V&R+!!!!"-"V&R,!!!!"-"V&R-!!!!"-"V&R.!!!!"-"V&R/!!!!"-"V
&R0!!!!"-"V&R1!!!!"-"V&R2!!!!"-"V&R3!!!!"-"V&R4!!!!"-"V&R5!!!!"-"V&RF!!!!"J"L&RG!!!!"J"L&RH!!!!"J"L&RI!!!!"J"L&RJ!!!!"J"L&RK!!!!"J"L
&RL!!!!"J"L&RM!!!!"J"L&RN!!!!"J"L&RO!!!!"J"L&RP!!!!"J"L&RQ!!!!"J"L&RR!!!!"J"L&RS!!!!"J"L&RT!!!!"J"L&RU!!!!"J"L&RV!!!!"J"L&RW!!!!"J"L
&RX!!!!"J"L&RY!!!!"J"L&Rz!"!#!^"!&R{!"!"!_""&S!!"!#!Z"!&S#!"!#!^"!&S$!!!"!_""&S(!#!#!Z"!&S)!6!!!q"*&S*!"!!"'"*&S+!#!!"&"*&S,!"!!"'"*
&S-!!!!"("*&S.!!!!"("*&S/!%!!!q"*&S0!%!!"'"*&S1!%!!"&"*&S2!%!!"'"*&S3!%!!"("*&S4!%!!"("*&S6!!!-"*!u&S7!!!-"*!u&S8!!!-"*!u&S9!!!-"*!u
&S:!!!-"*!u&S;!!!-"*!u&S<!!!""*""&S=!!!""*""&S>!!!""*""&S?!!!""*""&S@!!!""*""&SA!!!""*""&SB!!!-"*!u&SC!!!-"*!u&SD!!!-"*!u&SE!!!-"*!u
&SF!!!-"*!u&SG!!!-"*!u&SH!!!""*""&SI!!!""*""&SJ!!!""*""&SK!!!""*""&SL!!!""*""&SM!!!""*""&Ss!,!!!B"%&Sv!!!!!B"%&Sw!!!"!M"0&Sx!!!"!<"0
&Sy!2!"!<"0&Sz!!!"!<"0&S{!2!"!<"0&S|!!!"!<"0&S}!2!"!<"0&S~!!!"!<"0&T!!2!"!<"0&T#!!!"!M"0&T$!!!"!<"0&T%!2!"!<"0&T&!!!"!<"0&T'!2!"!<"0
&T(!!!"!<"0&T)!2!"!<"0&T*!!!"!<"0&T+!2!"!<"0&T,!!!"!<"0&T-!2!"!<"0&T.!!!"!M"0&T/!!!"!<"0&T0!2!"!<"0&T1!!!"!M"0&T2!!!"!<"0&T4!2!"!<"0
&T=!!!!!9">&T>!5!!!9">&T@!#!#!I"X&TA!#!#!I"X&TJ!,!!!B"%&TL!!!!!B"%&TO!!!!!?#+&TP!/!!!?#+&TQ!!!!!?"B&TR!/!!!?"B&Uk!"!'!K"R&Ul!"!&!K"S
&Um!"!$!K"U&Un!"!#!K"V&Uo!"!#!K"V&Up!"!%!K"T&Uq!"!'!K"R&Ur!"!(!K"Q&Us!"!(!K"Q&Ut!"!'!K"R&Uu!"!&!K"S&Uv!"!$!K"U&Uw!"!#!K"V&Ux!"!#!K"V
&Uy!"!%!K"T&Uz!"!'!K"R&U{!"!(!K"Q&U|!"!(!K"Q
]], "[\r\n]+", "")
EquipmentData.LegacyBBoxOverflowCount = math.floor(string.len(EquipmentData.LegacyBBoxOverflowData) / 11)

local function DecodeB91Byte(b)
    if b >= 94 then b = b - 3 end
    return b - 33
end

function EquipmentData.LookupLegacyBBoxOverflow(objType)
    local count = EquipmentData.LegacyBBoxOverflowCount or 0
    if count <= 0 then return nil end
    local data = EquipmentData.LegacyBBoxOverflowData
    local lo, hi = 1, count
    while lo <= hi do
        local mid = math.floor((lo + hi) * 0.5)
        local p = (mid - 1) * 11 + 1
        local o1, o2, o3 = string.byte(data, p, p + 2)
        local midId = DecodeB91Byte(o1) * 8281 + DecodeB91Byte(o2) * 91 + DecodeB91Byte(o3)
        if midId == objType then
            local x1, x2, y1, y2, w1, w2, h1, h2 = string.byte(data, p + 3, p + 10)
            local x = DecodeB91Byte(x1) * 91 + DecodeB91Byte(x2)
            local y = DecodeB91Byte(y1) * 91 + DecodeB91Byte(y2)
            local w = DecodeB91Byte(w1) * 91 + DecodeB91Byte(w2)
            local h = DecodeB91Byte(h1) * 91 + DecodeB91Byte(h2)
            if w > 0 and h > 0 then
                return { x = x, y = y, w = w, h = h }
            end
            return nil
        elseif midId < objType then
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    return nil
end

function EquipmentData.GetLegacyBBox(objType)
    if not objType or objType <= 0 then return nil end
    local cached = EquipmentData.LegacyBBoxCache[objType]
    if cached ~= nil then
        return cached or nil
    end
    local idx = (objType - 1) * 4 + 1
    local b1, b2, b3, b4 = string.byte(EquipmentData.LegacyBBoxData, idx, idx + 3)
    if b4 then
        local x, y, w, h = DecodeB91Byte(b1), DecodeB91Byte(b2), DecodeB91Byte(b3), DecodeB91Byte(b4)
        if w > 0 and h > 0 then
            local res = { x = x, y = y, w = w, h = h }
            EquipmentData.LegacyBBoxCache[objType] = res
            return res
        end
    end
    local ov = EquipmentData.LookupLegacyBBoxOverflow(objType)
    if ov then
        EquipmentData.LegacyBBoxCache[objType] = ov
        return ov
    end
    EquipmentData.LegacyBBoxCache[objType] = false
    return nil
end

function EquipmentData.HasStackVisualAlias(objType)
    objType = tonumber(objType) or 0
    return objType == 3821 or objType == 3824 or objType == 3818
end

-- Resolves stack-dependent TileArt IDs defined in UOSA tileart.uop (matching 3D World & Freeform):
--   Gold Coin   (3821 / 0x0EED): 1 -> 3821 (4x3), 2..5 -> 3822 (4x11), 6+ -> 3823 (32x24)
--   Silver Coin (3824 / 0x0EF0): 1 -> 3824 (4x8), 2..99 -> 3825 (14x16), 100+ -> 3826 (32x29)
--   Copper Coin (3818 / 0x0EEA): 1 -> 3818 (4x3), 2..5 -> 3819 (4x11), 6+ -> 3820 (32x24)
-- When quantity is nil or <= 0 (unquantified UI rule / catalog / out-of-stock slot),
-- defaults to the full pile TileArt so icons remain clearly visible.
function EquipmentData.ResolveVisualTileArtId(objType, quantity)
    objType = tonumber(objType) or 0
    if objType == 3821 then
        local q = tonumber(quantity)
        if not q or q <= 0 or q >= 6 then
            return 3823
        elseif q >= 2 then
            return 3822
        end
        return 3821
    elseif objType == 3824 then
        local q = tonumber(quantity)
        if not q or q <= 0 or q >= 100 then
            return 3826
        elseif q >= 2 then
            return 3825
        end
        return 3824
    elseif objType == 3818 then
        local q = tonumber(quantity)
        if not q or q <= 0 or q >= 6 then
            return 3820
        elseif q >= 2 then
            return 3819
        end
        return 3818
    end
    return objType
end

function EquipmentData.UpdateItemIcon(elementIcon, item, optObjectId)
    if not elementIcon or not item or not DoesWindowNameExist(elementIcon) then
        return 45, 45, 1.0
    end

    local hueId   = item.hueId or 0
    local isSpecialBoxHue = false
    local itemId  = tonumber(optObjectId) or tonumber(item.id) or tonumber(item.objectId) or 0
    if itemId > 0 and Interface then
        -- [BUG-564] Keep original bag hue for LootBoxID (visual marker moved to slot frame/bg + bottom LOOT band);
        -- preserve official TrapBoxID visual marker (Hue 1152).
        local trapId = tonumber(Interface.TrapBoxID) or 0
        if trapId > 0 and itemId == trapId then
            hueId = 1152
            isSpecialBoxHue = true
        end
    end
    local objType = tonumber(item.objectType) or tonumber(string.match(tostring(item.iconName or ""), "^(%d+)")) or 0
    local rawQty  = item.quantity
    if rawQty == nil then rawQty = item.amount end
    if rawQty == nil then rawQty = item.totalQuantity end
    local visualType = (objType > 0 and EquipmentData.ResolveVisualTileArtId)
        and EquipmentData.ResolveVisualTileArtId(objType, rawQty)
        or objType

    -- Match CC / CC Beta C++ ObjectInfo (45x45 max bounding box) 1:1 while guaranteeing a persistent
    -- TileArt texture handle (so container UnregisterWindowData calls never invalidate Hotbar/Paperdoll icons).
    local reqFn = RequestLegacyTileArt or RequestTileArt
    if visualType > 0 and reqFn then
        local cached = EquipmentData.TileArtCache[visualType]
        if not cached then
            local ok, tex, tx, ty, sc, nw, nh = pcall(reqFn, visualType, 45, 45)
            if ok and tex and tex ~= "" and nw and nw > 0 and nh and nh > 0 then
                cached = {
                    tex = tex,
                    tx  = tonumber(tx) or 0,
                    ty  = tonumber(ty) or 0,
                    sc  = sc or 1.0,
                    w   = nw,
                    h   = nh,
                }
                EquipmentData.TileArtCache[visualType] = cached
            end
        end
        if cached then
            item.iconName  = cached.tex
            item.iconTx    = cached.tx
            item.iconTy    = cached.ty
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

    local tx, ty = tonumber(item.iconTx) or 0, tonumber(item.iconTy) or 0
    local iconStr = tostring(item.iconName or "")
    if visualType > 0 and EquipmentData.GetLegacyBBox then
        local bb = EquipmentData.GetLegacyBBox(visualType)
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

    DynamicImageSetCustomShader(elementIcon, "UOSpriteUIShader", { hueId, visualType })
    DynamicImageSetTextureScale(elementIcon, sc)

    if (not isSpecialBoxHue) and item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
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


----------------------------------------------------------------
-- ItemProperties Tooltip System (Required by UOSA.exe C++ Engine)
----------------------------------------------------------------
ItemProperties = ItemProperties or {}
ItemProperties.DETAIL_SHORT = 1
ItemProperties.DETAIL_LONG  = 2
ItemProperties.FONT_SCALE   = 0.78
ItemProperties._WorldHoverItemData = ItemProperties._WorldHoverItemData or { itemId = 0, itemType = 0 }
ItemProperties.CurrentItemData = ItemProperties.CurrentItemData or ItemProperties._WorldHoverItemData
ItemProperties.TITLE_COLOR = { r = 243, g = 227, b = 49 }
ItemProperties.BODY_COLOR  = { r = 255, g = 255, b = 255 }
ItemProperties.HONOR_COLOR = { r = 163, g = 73, b = 164 }
ItemProperties._LabelTextBuf  = ItemProperties._LabelTextBuf or {}
ItemProperties._LabelColorBuf = ItemProperties._LabelColorBuf or {}
ItemProperties._RowColorPool  = ItemProperties._RowColorPool or {}
-- R-01-88: Pre-allocated zero-GC snapshot pool for C++ singleton CustomColorTitle/Body/Body2
ItemProperties._HoverColorSnap = ItemProperties._HoverColorSnap or {
    hoverId = 0,
    titleEnable = false,
    titleLabelIndex = 0,
    titleNotoEnable = false,
    titleNotoIndex = 0,
    bodyEnable = false,
    bodyLabelIndex = 0,
    bodyColor = { r = 255, g = 255, b = 255 },
    body2Enable = false,
    body2LabelIndex = 0,
    body2Color = { r = 255, g = 255, b = 255 },
}

local function GetPooledRowColor(rowIdx, r, g, b)
    local pool = ItemProperties._RowColorPool
    local c = pool[rowIdx]
    if not c then
        c = { r = r, g = g, b = b }
        pool[rowIdx] = c
    else
        c.r = r
        c.g = g
        c.b = b
    end
    return c
end

local function ResetCustomColorFlags()
    local ip = WindowData and WindowData.ItemProperties
    if not ip then
        return
    end
    local ct = ip.CustomColorTitle
    if ct then
        ct.Enable = false
        ct.LabelIndex = 0
        ct.NotorietyEnable = false
        ct.NotorietyIndex = 0
    end
    local cb1 = ip.CustomColorBody
    if cb1 then
        cb1.Enable = false
        cb1.LabelIndex = 0
    end
    local cb2 = ip.CustomColorBody2
    if cb2 then
        cb2.Enable = false
        cb2.LabelIndex = 0
    end
    local snap = ItemProperties._HoverColorSnap
    if snap then
        snap.hoverId = 0
        snap.titleEnable = false
        snap.titleLabelIndex = 0
        snap.titleNotoEnable = false
        snap.titleNotoIndex = 0
        snap.bodyEnable = false
        snap.bodyLabelIndex = 0
        snap.body2Enable = false
        snap.body2LabelIndex = 0
    end
end

function ItemProperties.ResetWindowDataProperties(id)
    if id == 0 then
        ResetCustomColorFlags()
    end
end
ItemProperties.VirtueData = {
    [1] = { iconId = 701, nameTid = 1051005, detailTid = 1052058 }, -- Honor
    [2] = { iconId = 706, nameTid = 1051001, detailTid = 1052053 }, -- Sacrifice
    [3] = { iconId = 700, nameTid = 1051004, detailTid = 1052057 }, -- Valor
    [4] = { iconId = 702, nameTid = 1051002, detailTid = 1053000 }, -- Compassion
    [5] = { iconId = 704, nameTid = 1051007, detailTid = 1052060 }, -- Honesty
    [6] = { iconId = 707, nameTid = 1051000, detailTid = 1052051 }, -- Humility
    [7] = { iconId = 703, nameTid = 1051006, detailTid = 1052059 }, -- Justice
    [8] = { iconId = 705, nameTid = 1051003, detailTid = 1052056 }, -- Spirituality
}

function ItemProperties.Initialize()
    if DoesWindowNameExist("ItemPropertiesWindowBackground") then
        local T   = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
        local wBg = T.TooltipBG or T.WindowBG or { r = 14, g = 18, b = 26 }
        WindowSetTintColor("ItemPropertiesWindowBackground", wBg.r, wBg.g, wBg.b)
        WindowSetAlpha("ItemPropertiesWindowBackground", 0.95)
    end

    if WindowData and WindowData.ItemProperties then
        WindowData.ItemProperties.numLabels = 0
        RegisterWindowData(WindowData.ItemProperties.Type, 0)
    end
    local ipEvent = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Event)
        or (SystemData and SystemData.Events and SystemData.Events.UPDATE_ITEM_PROPERTIES)
    if ipEvent then
        -- R-01-90: Subscribe to WindowData.ItemProperties.Event (fired AFTER UOSA.exe 0x00575ED7 sets UpdateInstanceId)
        -- instead of SystemData.Events.UPDATE_ITEM_PROPERTIES (fired BEFORE UpdateInstanceId is updated), so
        -- backpack/PD/3D hover tooltips work 100% AND background OPL fetches (UpdateInstanceId ~= 0) are blocked.
        WindowRegisterEventHandler("ItemProperties", ipEvent, "ItemProperties.OnUpdateItemPropertiesEvent")
    end
end

function ItemProperties.Shutdown()
    if Interface and Interface.IsShuttingDown then return end
    if WindowData and WindowData.ItemProperties then
        UnregisterWindowData(WindowData.ItemProperties.Type, 0)
    end
end

function ItemProperties.CreatePropsLabels(numLabelsNeeded)
    if not WindowData or not WindowData.ItemProperties then
        return
    end
    local numHave = WindowData.ItemProperties.numLabels or 0
    if numHave >= numLabelsNeeded then
        return
    end

    for i = numHave + 1, numLabelsNeeded do
        local labelName = "ItemPropertiesItemLabel" .. i
        if not DoesWindowNameExist(labelName) then
            CreateWindowFromTemplate(labelName, "ItemPropItemDef", "ItemProperties")
        end
        WindowClearAnchors(labelName)
        if i == 1 then
            WindowAddAnchor(labelName, "top", "ItemProperties", "top", 0, 5)
        else
            WindowAddAnchor(labelName, "bottom", "ItemPropertiesItemLabel" .. (i - 1), "top", 0, 2)
        end
    end
    WindowData.ItemProperties.numLabels = numLabelsNeeded
end

function ItemProperties.HideAllPropsLabels()
    if not WindowData or not WindowData.ItemProperties then
        return
    end
    local numHave = WindowData.ItemProperties.numLabels or 0
    for i = 1, numHave do
        local labelName = "ItemPropertiesItemLabel" .. i
        if DoesWindowNameExist(labelName) then
            WindowSetShowing(labelName, false)
        end
    end
end

function ItemProperties.OnUpdateItemPropertiesEvent()
    local updId = WindowData and WindowData.UpdateInstanceId
    if updId ~= nil and updId ~= 0 then
        -- [BUG-050] Invalidate cached snapshot and immediately notify TreasureHuntNavi on background OPL arrival
        if ItemProperties.CachedObjectProps then
            ItemProperties.CachedObjectProps[updId] = nil
        end
        if ItemProperties._HotbarDisplayInfoCache then
            ItemProperties._HotbarDisplayInfoCache[updId] = nil
        end
        if ItemProperties.FailedPropsCooldown then
            ItemProperties.FailedPropsCooldown[updId] = nil
        end
        local liveData = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[updId]
        local wasBridgePending = (ItemProperties.BridgeOwnedProps and ItemProperties.BridgeOwnedProps[updId] == true)
            and (ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[updId] ~= nil)
        if wasBridgePending and liveData and ItemProperties.CacheObjectPropsSnapshot then
            ItemProperties.CacheObjectPropsSnapshot(updId, liveData)
        end
        local thn = Artemis and Artemis.TreasureHuntNavi
        if thn and thn.OnLiveObjectPropsObserved then
            local isTrackedMap = (thn.MapById and thn.MapById[updId] ~= nil)
                or (thn.StandaloneDigWatch and thn.StandaloneDigWatch.mapId == updId)
            if isTrackedMap and liveData then
                pcall(thn.OnLiveObjectPropsObserved, updId, liveData)
            end
        end
        -- [BUG-321] Immediately recover timed-out ContainerFilter/ContainerSearch item when background OPL arrives
        local cf = Artemis and Artemis.ContainerFilter
        if cf and cf.ParsedCache and cf.ParsedCache[updId] and cf.ParsedCache[updId].oplTimedOut and cf.NotifyLiveOplArrived then
            pcall(cf.NotifyLiveOplArrived, updId)
        end
        -- [BUG-387] O(1) OPL arrival notification for container charge badges & hotbar total charges
        if ContainerWindow and ContainerWindow.OnItemOplArrived then
            pcall(ContainerWindow.OnItemOplArrived, updId)
        end
        if HotbarSystem and HotbarSystem.OnItemOplArrived then
            pcall(HotbarSystem.OnItemOplArrived, updId)
        end
        -- [BUG-572] Snapshot & release bridge-owned one-shot async OPL subscription (ML-03)
        if ItemProperties.BridgeOwnedProps and ItemProperties.BridgeOwnedProps[updId] == true then
            liveData = liveData or (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[updId])
            local snap = (ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[updId] and ItemProperties.CachedObjectProps[updId].data)
                or (liveData and ItemProperties.CacheObjectPropsSnapshot and ItemProperties.CacheObjectPropsSnapshot(updId, liveData))
                or nil
            if snap and IsMobile and IsMobile(updId) and snap.PropertiesList and snap.PropertiesList[1]
                and Artemis and Artemis.DataStore and Artemis.DataStore.RecordMobileMeta then
                local firstLine = snap.PropertiesList[1]
                if WindowUtils and WindowUtils.translateMarkup then
                    firstLine = WindowUtils.translateMarkup(firstLine)
                end
                Artemis.DataStore.RecordMobileMeta(updId, firstLine)
            end
            if ItemProperties.PendingRegisteredProps then
                ItemProperties.PendingRegisteredProps[updId] = nil
            end
            ItemProperties.BridgeOwnedProps[updId] = nil
            if ItemProperties.PendingPropsRetries then
                ItemProperties.PendingPropsRetries[updId] = nil
            end
            local isHovered = (WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover == updId)
            local isPinned  = (ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(updId))
                or (thn and thn.IsPinnedOplMap and thn.IsPinnedOplMap(updId) == true)
            local inCharge  = (ContainerWindow and ContainerWindow.ChargeInFlight and ContainerWindow.ChargeInFlight[updId] ~= nil)
            if not isHovered and not isPinned and not inCharge and UnregisterWindowData then
                pcall(UnregisterWindowData, WindowData.ItemProperties.Type, updId)
            end
        end
        return
    end
    ItemProperties.UpdateItemPropertiesData(true)
end

-- BUG-359: Self-character tooltip toggle (O(1) cached boolean + DataStore persistence; default: true)
ItemProperties.ShowSelfTooltip = nil

function ItemProperties.IsSelfTooltipEnabled()
    if ItemProperties.ShowSelfTooltip ~= nil then
        return ItemProperties.ShowSelfTooltip == true
    end
    local val = true
    if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
        val = (Artemis.DataStore.LoadBoolean("Tooltip_ShowSelfTooltip", true) ~= false)
    elseif Interface and Interface.LoadBoolean then
        val = (Interface.LoadBoolean("Artemis_Tooltip_ShowSelfTooltip", true) ~= false)
    end
    ItemProperties.ShowSelfTooltip = val
    return val
end

function ItemProperties.SetSelfTooltipEnabled(enabled)
    local v = (enabled == true)
    ItemProperties.ShowSelfTooltip = v
    if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
        pcall(Artemis.DataStore.SaveBoolean, "Tooltip_ShowSelfTooltip", v)
    elseif Interface and Interface.SaveBoolean then
        pcall(Interface.SaveBoolean, "Artemis_Tooltip_ShowSelfTooltip", v)
    end
    if not v and WindowData and WindowData.ItemProperties then
        local selfPid = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
        if selfPid > 0
            and tonumber(WindowData.ItemProperties.CurrentHover) == selfPid
            and WindowData.ItemProperties.CurrentType == WindowData.ItemProperties.TYPE_ITEM
            and DoesWindowNameExist("ItemProperties")
        then
            WindowSetShowing("ItemProperties", false)
        end
    end
end

-- BUG-490: Strip leading stack count prefix (e.g. "50 Weaken", "1,250 ブラックパール") from OPL line 1
-- without touching names like "20th Anniversary ..." or corrupting UTF-8 multi-byte sequences.
local function StripLeadingStackQuantityW(nameW)
    if nameW == nil or nameW == L"" then return nameW end
    if Artemis and Artemis.S then
        local u8 = Artemis.S(nameW)
        if type(u8) == "string" and u8 ~= "" then
            local s = u8
            while true do
                local ns1, n1 = string.gsub(s, "^%s+", "")
                local ns2, n2 = string.gsub(ns1, "^\227\128\128", "")
                s = ns2
                if n1 == 0 and n2 == 0 then break end
            end
            local digits, rest = string.match(s, "^([%d,]+)(.+)$")
            if digits and string.find(digits, "%d") and rest then
                local afterSp, sp1 = string.gsub(rest, "^%s+", "")
                local sp2 = 0
                if sp1 == 0 then
                    afterSp, sp2 = string.gsub(rest, "^\227\128\128", "")
                end
                if sp1 > 0 or sp2 > 0 then
                    while true do
                        local ns1, c1 = string.gsub(afterSp, "^%s+", "")
                        local ns2, c2 = string.gsub(ns1, "^\227\128\128", "")
                        afterSp = ns2
                        if c1 == 0 and c2 == 0 then break end
                    end
                    if afterSp ~= "" then
                        local WRaw = (Artemis and (Artemis.W_Raw or Artemis.W)) or towstring
                        return WRaw(afterSp)
                    end
                end
            end
        end
    end
    return nameW
end

function ItemProperties.UpdateItemPropertiesData(fromHoverEvent)
    if not WindowData or not WindowData.ItemProperties then
        return
    end
    if WindowData.ItemProperties.CurrentHover == 0 then
        ItemProperties._SilentOplProbeId    = nil
        ItemProperties._IsWorldHoverTooltip = false
        ItemProperties._LastWorldHoverId    = 0
        ResetCustomColorFlags()
        if DoesWindowNameExist("ItemProperties") then
            WindowSetShowing("ItemProperties", false)
        end
        return
    end

    local id = WindowData.ItemProperties.CurrentHover
    local curType = WindowData.ItemProperties.CurrentType

    -- [BUG-630] Silent OPL Probe handler (zero tooltip flicker, instant yield on any user hover/world hover)
    local silentId = tonumber(ItemProperties._SilentOplProbeId) or 0
    if silentId > 0 then
        if tonumber(id) == silentId
            and curType == WindowData.ItemProperties.TYPE_ITEM
            and WindowData.ItemProperties.WorldObject ~= true
        then
            if DoesWindowNameExist("ItemProperties") then
                WindowSetShowing("ItemProperties", false)
            end
            local sData = WindowData.ItemProperties[0]
            local sListN = (sData and type(sData.PropertiesList) == "table") and #sData.PropertiesList or 0
            local sTidsN = (sData and type(sData.PropertiesTids) == "table") and #sData.PropertiesTids or 0
            local hasSpecialCnt = false
            if sData and (sListN > 0 or sTidsN > 0) and ItemProperties.ResolveSpecialContainerCount then
                local spCnt = ItemProperties.ResolveSpecialContainerCount(silentId, sData)
                hasSpecialCnt = (spCnt ~= nil)
            end
            if sData and (hasSpecialCnt or sListN >= 2 or sTidsN >= 2) then
                if ContainerWindow and ContainerWindow.OnItemOplArrived then
                    pcall(ContainerWindow.OnItemOplArrived, silentId, sData)
                end
                if ContainerWindow and ContainerWindow.NotifySilentSubContProbeResult then
                    pcall(ContainerWindow.NotifySilentSubContProbeResult, silentId, sData)
                else
                    ItemProperties.CancelSilentOplProbe(true)
                end
            end
            return
        else
            -- User hovered a 3D world object or another UI item -> yield immediately (0ms priority)
            ItemProperties._SilentOplProbeId = nil
        end
    end

    local curItem = ItemProperties.CurrentItemData
    local curMatchId = curItem and (curItem._hoverId or curItem.itemId) or nil
    if not curItem or curMatchId ~= id or curItem.itemType ~= curType then
        local worldItem = ItemProperties._WorldHoverItemData
        worldItem.itemId = id
        worldItem.itemType = curType
        worldItem._hoverId = nil
        worldItem._rawItemId = nil
        ItemProperties.CurrentItemData = worldItem
        -- BUG-610: Explicitly mark live 3D scene world hover & sync WorldObject=true
        -- so OverheadText never drops back to a neighboring NPC when SetActiveItem cleared WorldObject earlier.
        ItemProperties._IsWorldHoverTooltip = true
        ItemProperties._LastWorldHoverId    = tonumber(id) or 0
        WindowData.ItemProperties.WorldObject = true
    else
        curItem.itemType = curType
        if curItem == ItemProperties._WorldHoverItemData and (tonumber(id) or 0) > 0 then
            ItemProperties._IsWorldHoverTooltip = true
            ItemProperties._LastWorldHoverId    = tonumber(id) or 0
            WindowData.ItemProperties.WorldObject = true
        end
    end

    local labelText = ItemProperties._LabelTextBuf
    local labelColors = ItemProperties._LabelColorBuf
    for k = #labelText, 1, -1 do
        labelText[k] = nil
    end
    for k = #labelColors, 1, -1 do
        labelColors[k] = nil
    end
    local numLabels = 0

    ItemProperties.HideAllPropsLabels()

    -- BUG-359: O(1) self-character tooltip suppression gate (skips label/string/layout work when disabled)
    if curType == WindowData.ItemProperties.TYPE_ITEM
        and not ItemProperties.IsSelfTooltipEnabled()
    then
        local selfPid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
        if selfPid > 0 and tonumber(id) == selfPid then
            if DoesWindowNameExist("ItemProperties") then
                WindowSetShowing("ItemProperties", false)
            end
            return
        end
    end

    if ItemProperties.CurrentItemData.itemType == WindowData.ItemProperties.TYPE_ITEM then
        local data = WindowData.ItemProperties[0]
        if data and data.PropertiesList then
            -- BUG-030 & BUG-050: Lightweight O(1) sync hook when live OPL arrives for a tracked treasure map or world chest
            if id and id ~= 0 and Artemis and Artemis.TreasureHuntNavi then
                local thn = Artemis.TreasureHuntNavi
                if ((thn.MapById and thn.MapById[id]) or (thn.StandaloneDigWatch and thn.StandaloneDigWatch.mapId == id))
                    and thn.OnLiveObjectPropsObserved
                then
                    pcall(thn.OnLiveObjectPropsObserved, id, data)
                elseif thn.OnNearbyTreasureObjectObserved
                    and (WindowData.ItemProperties.WorldObject == true or not (DoesPlayerHaveItem and DoesPlayerHaveItem(id)))
                then
                    local firstLine = data.PropertiesList and data.PropertiesList[1]
                    pcall(thn.OnNearbyTreasureObjectObserved, id, "world_hover", firstLine, data)
                end
            end
            -- [BUG-321] Immediately recover timed-out ContainerFilter/ContainerSearch item on mouseover OPL arrival
            if id and id ~= 0 and data.PropertiesList and #data.PropertiesList > 0 then
                if ItemProperties._HotbarDisplayInfoCache then
                    ItemProperties._HotbarDisplayInfoCache[id] = nil
                end
                local cf = Artemis and Artemis.ContainerFilter
                if cf and cf.ParsedCache and cf.ParsedCache[id] and cf.ParsedCache[id].oplTimedOut and cf.NotifyLiveOplArrived then
                    pcall(cf.NotifyLiveOplArrived, id, data)
                end
                -- [BUG-387] O(1) mouseover OPL sync for container charge badges & hotbar total charges
                if ContainerWindow and ContainerWindow.OnItemOplArrived then
                    pcall(ContainerWindow.OnItemOplArrived, id, data)
                end
                if HotbarSystem and HotbarSystem.OnItemOplArrived then
                    pcall(HotbarSystem.OnItemOplArrived, id, data)
                end
            end
            local propList = data.PropertiesList
            local propLen = table.getn(propList)
            local colorList = data.ColorList or {}
            local customTitle = WindowData.ItemProperties.CustomColorTitle
            local customBody  = WindowData.ItemProperties.CustomColorBody
            local customBody2 = WindowData.ItemProperties.CustomColorBody2
            local snap = ItemProperties._HoverColorSnap

            if fromHoverEvent and id ~= 0 and snap then
                snap.hoverId = id
                snap.titleEnable = (customTitle ~= nil and customTitle.Enable == true)
                snap.titleLabelIndex = (customTitle and tonumber(customTitle.LabelIndex)) or 0
                snap.titleNotoEnable = (customTitle ~= nil and customTitle.NotorietyEnable == true)
                snap.titleNotoIndex = (customTitle and tonumber(customTitle.NotorietyIndex)) or 0
                snap.bodyEnable = (customBody ~= nil and customBody.Enable == true and customBody.Color ~= nil)
                snap.bodyLabelIndex = (customBody and tonumber(customBody.LabelIndex)) or 0
                if snap.bodyEnable and customBody.Color then
                    snap.bodyColor.r = customBody.Color.r
                    snap.bodyColor.g = customBody.Color.g
                    snap.bodyColor.b = customBody.Color.b
                end
                snap.body2Enable = (customBody2 ~= nil and customBody2.Enable == true and customBody2.Color ~= nil)
                snap.body2LabelIndex = (customBody2 and tonumber(customBody2.LabelIndex)) or 0
                if snap.body2Enable and customBody2.Color then
                    snap.body2Color.r = customBody2.Color.r
                    snap.body2Color.g = customBody2.Color.g
                    snap.body2Color.b = customBody2.Color.b
                end
            end

            local useSnap = (not fromHoverEvent) and snap ~= nil and id ~= 0 and snap.hoverId == id
            local tEnable     = useSnap and snap.titleEnable     or (customTitle ~= nil and customTitle.Enable == true)
            local tLabelIdx   = useSnap and snap.titleLabelIndex or (customTitle and tonumber(customTitle.LabelIndex)) or 0
            local tNotoEnable = useSnap and snap.titleNotoEnable or (customTitle ~= nil and customTitle.NotorietyEnable == true)
            local tNotoIdx    = useSnap and snap.titleNotoIndex  or (customTitle and tonumber(customTitle.NotorietyIndex)) or 0
            local b1Enable    = useSnap and snap.bodyEnable      or (customBody ~= nil and customBody.Enable == true and customBody.Color ~= nil)
            local b1LabelIdx  = useSnap and snap.bodyLabelIndex  or (customBody and tonumber(customBody.LabelIndex)) or 0
            local b1Color     = useSnap and snap.bodyColor       or (customBody and customBody.Color)
            local b2Enable    = useSnap and snap.body2Enable     or (customBody2 ~= nil and customBody2.Enable == true and customBody2.Color ~= nil)
            local b2LabelIdx  = useSnap and snap.body2LabelIndex or (customBody2 and tonumber(customBody2.LabelIndex)) or 0
            local b2Color     = useSnap and snap.body2Color      or (customBody2 and customBody2.Color)

            for i = 1, propLen do
                local rawLine = propList[i]
                local cleanLine = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(rawLine)) or rawLine
                if i == 1 then
                    numLabels = numLabels + 1
                    labelText[numLabels] = cleanLine
                    if Interface and Interface.CurrentHonor == id and id ~= 0 then
                        labelColors[numLabels] = ItemProperties.HONOR_COLOR
                    elseif tEnable and i == tLabelIdx and tNotoEnable then
                        local notoIdx = (tonumber(tNotoIdx) or 0) + 1
                        labelColors[numLabels] = (NameColor and NameColor.TextColors and NameColor.TextColors[notoIdx]) or ItemProperties.TITLE_COLOR
                    elseif IsMobile and IsMobile(id) and WindowData and WindowData.MobileName and WindowData.MobileName[id] and WindowData.MobileName[id].Notoriety then
                        local notoIdx = (tonumber(WindowData.MobileName[id].Notoriety) or 0) + 1
                        labelColors[numLabels] = (NameColor and NameColor.TextColors and NameColor.TextColors[notoIdx]) or ItemProperties.TITLE_COLOR
                    else
                        labelColors[numLabels] = ItemProperties.TITLE_COLOR
                    end
                elseif ItemProperties.CurrentItemData.detail == nil or ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG or ItemProperties.CurrentItemData.itemLoc ~= nil then
                    numLabels = numLabels + 1
                    labelText[numLabels] = cleanLine
                    local colorIdx = (numLabels * 4) - 3
                    if b1Enable and i == b1LabelIdx and b1Color then
                        labelColors[numLabels] = b1Color
                    elseif b2Enable and i == b2LabelIdx and b2Color then
                        labelColors[numLabels] = b2Color
                    elseif colorList[colorIdx + 1] ~= nil and colorList[colorIdx + 2] ~= nil and colorList[colorIdx + 3] ~= nil then
                        labelColors[numLabels] = GetPooledRowColor(
                            numLabels,
                            colorList[colorIdx + 1],
                            colorList[colorIdx + 2],
                            colorList[colorIdx + 3]
                        )
                    else
                        labelColors[numLabels] = ItemProperties.BODY_COLOR
                    end
                end
            end
        end
        -- BUG-037: Supplement "Completed by / 発掘者 :" line on hovered completed treasure maps when C++ [0] cache is stale
        if id and id ~= 0 and Artemis and Artemis.TreasureHuntNavi
            and Artemis.TreasureHuntNavi.MapById and Artemis.TreasureHuntNavi.MapById[id]
        then
            local thnEntry = Artemis.TreasureHuntNavi.MapById[id]
            if thnEntry and thnEntry.completed then
                local hasCompletedLine = false
                if data and type(data.PropertiesTids) == "table" then
                    for ti = 1, #data.PropertiesTids do
                        if tonumber(data.PropertiesTids[ti]) == 1041507 then
                            hasCompletedLine = true
                            break
                        end
                    end
                end
                if not hasCompletedLine then
                    for li = 1, numLabels do
                        local lw = labelText[li]
                        if lw and lw ~= L"" then
                            local ls = (Artemis and Artemis.S and Artemis.S(lw)) or WStringToString(lw) or ""
                            if ls ~= "" then
                                local lLow = string.lower(ls)
                                if string.find(ls, "発掘者", 1, true) or string.find(lLow, "completed by", 1, true) then
                                    hasCompletedLine = true
                                    break
                                end
                            end
                        end
                    end
                end
                if not hasCompletedLine then
                    local W = (Artemis and Artemis.W) or towstring
                    local compW = nil
                    -- Priority 1: Reuse real server-localized line from CachedObjectProps[id]
                    local cached = ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[id]
                    local cData = cached and cached.data
                    if cData and type(cData.PropertiesList) == "table" then
                        for ci = 1, #cData.PropertiesList do
                            local cTid = (type(cData.PropertiesTids) == "table") and tonumber(cData.PropertiesTids[ci]) or 0
                            local cw = cData.PropertiesList[ci]
                            if cw and cw ~= L"" then
                                local cs = (Artemis and Artemis.S and Artemis.S(cw)) or WStringToString(cw) or ""
                                local cLow = string.lower(cs)
                                if cTid == 1041507 or string.find(cs, "発掘者", 1, true) or string.find(cLow, "completed by", 1, true) then
                                    compW = cw
                                    break
                                end
                            end
                        end
                    end
                    -- Priority 2: Synthesize via official Cliloc TID 1041507 using entry.completedBy or player name
                    if not compW then
                        local digger = thnEntry.completedBy
                        if not digger or digger == "" then
                            local pid = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
                            local mobN = pid > 0 and WindowData and WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].MobName
                            if mobN and mobN ~= L"" then
                                digger = (Artemis and Artemis.S and Artemis.S(mobN)) or WStringToString(mobN) or ""
                            end
                        end
                        local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
                        if digger and digger ~= "" then
                            local tidFmt = GetStringFromTid and GetStringFromTid(1041507) or nil
                            if tidFmt and tidFmt ~= L"" and ReplaceTokens then
                                local okR, resW = pcall(ReplaceTokens, tidFmt, { W(digger) })
                                if okR and resW and resW ~= L"" then
                                    compW = resW
                                end
                            end
                            if not compW then
                                compW = W(isEn and ("completed by " .. digger) or ("発掘者 : " .. digger))
                            end
                        else
                            compW = W(isEn and "Completed (Navi)" or "発掘済み (ナビ同期)")
                        end
                    end
                    if compW and compW ~= L"" then
                        numLabels = numLabels + 1
                        labelText[numLabels] = compW
                        labelColors[numLabels] = { r = 165, g = 235, b = 190 }
                    end
                end
            end
        end
        -- [BUG-061] 1-line Equipment Appraisal Summary + Loot-Container-Only Alt+Right-Click Hint
        if id and id ~= 0 and numLabels > 0 and not (IsMobile and IsMobile(id)) then
            local W = (Artemis and Artemis.W) or towstring
            local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
            local oplLines, oplLinesLow = {}, {}
            for li = 1, numLabels do
                local lw = labelText[li]
                if lw and lw ~= L"" then
                    local ls = (Artemis and Artemis.S and Artemis.S(lw)) or WStringToString(lw) or ""
                    if ls ~= "" then
                        oplLines[#oplLines + 1] = ls
                        oplLinesLow[#oplLinesLow + 1] = string.lower(ls)
                    end
                end
            end

            -- (1) Equipment Appraisal 1-line summary (shared EntertainmentHub engine, zero duplicate OPL fetch)
            local Ent = Artemis and (Artemis.Entertainment or Artemis.EntertainmentHub)
            if Ent and Ent.AppraiseFromLines and Ent.FormatAppraisalTooltipLine and #oplLines > 1 then
                local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
                local oType = oInfo and tonumber(oInfo.objectType) or 0
                local oHue  = oInfo and tonumber(oInfo.hueId) or 0
                local okA, resA = pcall(Ent.AppraiseFromLines, oplLines, id, oType, oHue)
                if okA and resA then
                    local appText, appCol = Ent.FormatAppraisalTooltipLine(resA, isEn)
                    if appText and appText ~= "" then
                        numLabels = numLabels + 1
                        labelText[numLabels]   = W(appText)
                        labelColors[numLabels] = appCol or { r = 245, g = 200, b = 80 }
                    end
                end
            end

            -- (1.5) [BUG-483] Dyed/colored item Hue ID + English color name (read-only ObjectInfo; zero extra packets)
            local oInfoHue = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
            local oHue = oInfoHue and tonumber(oInfoHue.hueId) or 0
            if oHue > 0 and HuesInfo and HuesInfo.FormatHue then
                local hueLine = "◆ " .. HuesInfo.FormatHue(oHue)
                local hCol = { r = 210, g = 224, b = 245 }
                if type(HueRGBAValue) == "function" then
                    local okRgb, hr, hg, hb = pcall(HueRGBAValue, oHue)
                    if okRgb and hr ~= nil and hg ~= nil and hb ~= nil then
                        local rN = math.max(0, math.min(255, tonumber(hr) or 210))
                        local gN = math.max(0, math.min(255, tonumber(hg) or 224))
                        local bN = math.max(0, math.min(255, tonumber(hb) or 245))
                        hCol = {
                            r = math.floor(rN * 0.45 + 210 * 0.55 + 0.5),
                            g = math.floor(gN * 0.45 + 224 * 0.55 + 0.5),
                            b = math.floor(bN * 0.45 + 245 * 0.55 + 0.5),
                        }
                    end
                end
                numLabels = numLabels + 1
                labelText[numLabels]   = W(hueLine)
                labelColors[numLabels] = hCol
            end

            -- (2) Loot-Container-Only Alt+Right-Click Hint (Corpses / Treasure Chests / Dragon's Nests only — NEVER player backpack/bank/secure)
            local cf = Artemis and Artemis.ContainerFilter
            if cf and cf.IsLootContainerForHint and cf.GetItemKeywordState and #oplLines >= 1 then
                local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
                local parentCid = oInfo and tonumber(oInfo.containerId) or 0
                if parentCid == 0 and ContainerWindow and ContainerWindow.HoveredSlot and ContainerWindow.HoveredSlot.windowName then
                    local hWin = ContainerWindow.HoveredSlot.windowName
                    if DoesWindowNameExist(hWin) then
                        parentCid = WindowGetId(hWin) or 0
                    end
                end
                if parentCid > 0 and cf.IsLootContainerForHint(parentCid) then
                    local kwState = cf.GetItemKeywordState(oplLines[1], oplLinesLow)
                    local hintStr, hintCol
                    if kwState == "exclude" then
                        hintStr = isEn and "[Excluded (Dim) · Alt+R-Click to restore]" or "[除外中(暗転) · Alt+右クリックで解除]"
                        hintCol = { r = 148, g = 160, b = 178 }
                    elseif kwState == "highlight" then
                        hintStr = isEn and "[★Highlighted · Alt+R-Click to remove]" or "[★強調中 · Alt+右クリックで解除]"
                        hintCol = { r = 248, g = 148, b = 158 }
                    else
                        hintStr = isEn and "[Alt+R-Click: Dim / ★Highlight]" or "[Alt+右クリック: 暗くする / ★強調]"
                        hintCol = { r = 136, g = 148, b = 166 }
                    end
                    numLabels = numLabels + 1
                    labelText[numLabels]   = W(hintStr)
                    labelColors[numLabels] = hintCol
                end
            end
        end

        if ItemProperties.CurrentItemData.itemLoc and HotbarSystem and HotbarSystem.GetTooltipInfoForSlot then
            local tInfo = HotbarSystem.GetTooltipInfoForSlot(ItemProperties.CurrentItemData.itemLoc, SystemData.UserAction.TYPE_USE_ITEM, id)
            if tInfo and tInfo.charges ~= nil then
                local ownCnt = (tonumber(tInfo.chargedCount) and tonumber(tInfo.chargedCount) > 0) and tonumber(tInfo.chargedCount) or (tonumber(tInfo.instanceCount) or 0)
                local totChg = tonumber(tInfo.totalCharges) or 0
                if ownCnt > 1 and totChg > 0 then
                    local W = (Artemis and Artemis.W) or towstring
                    local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
                    numLabels = numLabels + 1
                    labelText[numLabels] = W(isEn
                        and string.format("Owned: %d / Total Charges: %d", ownCnt, totChg)
                        or  string.format("所持: %d個 / 合計チャージ: %d", ownCnt, totChg))
                    labelColors[numLabels] = { r = 125, g = 225, b = 255 }
                end
            end
        end
        if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnItemHovered then
            pcall(Artemis.RunebookManager.OnItemHovered, id, labelText[1])
        end
    elseif ItemProperties.CurrentItemData.itemType == WindowData.ItemProperties.TYPE_ACTION then
        local actType = ItemProperties.CurrentItemData.actionType
        local actId = (ItemProperties.CurrentItemData._rawItemId ~= nil) and ItemProperties.CurrentItemData._rawItemId or id
        local itemLoc = ItemProperties.CurrentItemData.itemLoc
        if itemLoc ~= nil and itemLoc.subIndex == nil then
            itemLoc.subIndex = 0
        end
        if actType == SystemData.UserAction.TYPE_SKILL and CSVUtilities and WindowData.SkillsCSV then
            local skillId = id - 1
            local abilityId = CSVUtilities.getRowIdWithColumnValue(WindowData.SkillsCSV, "ServerId", skillId)
            if abilityId and WindowData.SkillsCSV[abilityId] then
                numLabels = numLabels + 1
                labelText[numLabels] = GetStringFromTid(WindowData.SkillsCSV[abilityId].NameTid)
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
                local detailTid = WindowData.SkillsCSV[abilityId].DescriptionTid
                if detailTid ~= nil and ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
                    local rawDesc = GetStringFromTid(detailTid)
                    numLabels = numLabels + 1
                    labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(rawDesc)) or rawDesc
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                end
            end
        elseif actType == SystemData.UserAction.TYPE_SPELL and GetAbilityData then
            local icon, serverId, tid, desctid = GetAbilityData(id)
            if tid ~= nil and tid ~= 0 then
                numLabels = numLabels + 1
                labelText[numLabels] = GetStringFromTid(tid)
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
            end
            if desctid ~= nil and desctid ~= 0 and ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
                local rawDesc = GetStringFromTid(desctid)
                numLabels = numLabels + 1
                labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(rawDesc)) or rawDesc
                labelColors[numLabels] = ItemProperties.BODY_COLOR
            end
            if ItemProperties.CurrentItemData.body ~= nil and ItemProperties.CurrentItemData.body ~= L"" then
                numLabels = numLabels + 1
                labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(ItemProperties.CurrentItemData.body)) or ItemProperties.CurrentItemData.body
                labelColors[numLabels] = ItemProperties.BODY_COLOR
            end
        elseif actType == SystemData.UserAction.TYPE_WEAPON_ABILITY and EquipmentData and EquipmentData.CurrentWeaponAbilities and GetAbilityData then
            local moveId = EquipmentData.CurrentWeaponAbilities[id]
            if moveId and moveId ~= 0 then
                local abilityId = moveId + (EquipmentData.WEAPONABILITY_ABILITYOFFSET or 1000)
                local icon, serverId, tid, desctid = GetAbilityData(abilityId)
                if tid ~= nil and tid ~= 0 then
                    numLabels = numLabels + 1
                    labelText[numLabels] = GetStringFromTid(tid)
                    labelColors[numLabels] = ItemProperties.TITLE_COLOR
                end
                if desctid ~= nil and desctid ~= 0 and ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
                    local rawDesc = GetStringFromTid(desctid)
                    numLabels = numLabels + 1
                    labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(rawDesc)) or rawDesc
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                end
            end
        elseif actType == SystemData.UserAction.TYPE_RACIAL_ABILITY and itemLoc and GetAbilityData then
            local iconId = UserActionGetIconId(itemLoc.hotbarId, itemLoc.itemIndex, itemLoc.subIndex)
            local icon, serverId, tid, desctid = GetAbilityData(iconId)
            if tid ~= nil and tid ~= 0 then
                numLabels = numLabels + 1
                labelText[numLabels] = GetStringFromTid(tid)
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
            end
            if desctid ~= nil and desctid ~= 0 and ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
                local rawDesc = GetStringFromTid(desctid)
                numLabels = numLabels + 1
                labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(rawDesc)) or rawDesc
                labelColors[numLabels] = ItemProperties.BODY_COLOR
            end
        elseif actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
            local actId = ItemProperties.CurrentItemData.itemId
            local numActId = tonumber(actId) or 0
            -- BUG-490 / BUG-415: Guard RegisterWindowData for high-bit UseObjectType IDs (actId >= 2^31)
            local canRegQty = (numActId > 0 and numActId < 2147483648)
            local wasRegistered = (canRegQty and WindowData.ObjectTypeQuantity and WindowData.ObjectTypeQuantity[actId] ~= nil) or false
            if canRegQty and not wasRegistered then
                RegisterWindowData(WindowData.ObjectTypeQuantity.Type, actId)
            end
            local item = (canRegQty and WindowData.ObjectTypeQuantity and WindowData.ObjectTypeQuantity[actId]) or nil
            local tInfo = (HotbarSystem and HotbarSystem.GetTooltipInfoForObjectType)
                and HotbarSystem.GetTooltipInfoForObjectType(ItemProperties.CurrentItemData.itemLoc, actId)
                or nil
            local displayName = (tInfo and tInfo.itemName and tInfo.itemName ~= L"" and tInfo.itemName)
                or (item and item.name)
                or nil
            if displayName ~= nil and displayName ~= L"" then
                numLabels = numLabels + 1
                if tInfo and (tInfo.isEquipment or tInfo.charges ~= nil or tInfo.isContainer) then
                    labelText[numLabels] = displayName
                else
                    -- BUG-490: Avoid duplicate stack count (e.g. "50 50 Weaken") when OPL line 1 already starts with stack qty
                    local itemQty = (item and tonumber(item.quantity)) or nil
                    local totalQty = (itemQty and itemQty > 0 and itemQty)
                        or (tInfo and tonumber(tInfo.totalQuantity))
                        or itemQty
                        or 0
                    local cleanNameW = StripLeadingStackQuantityW(displayName)
                    labelText[numLabels] = towstring(totalQty) .. L" " .. cleanNameW
                end
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
                if tInfo and tInfo.chargeText and tInfo.chargeText ~= L"" then
                    numLabels = numLabels + 1
                    labelText[numLabels] = tInfo.chargeText
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                end
                if tInfo and tInfo.charges ~= nil then
                    local ownCnt = (tonumber(tInfo.chargedCount) and tonumber(tInfo.chargedCount) > 0) and tonumber(tInfo.chargedCount) or (tonumber(tInfo.instanceCount) or 0)
                    local totChg = tonumber(tInfo.totalCharges) or 0
                    if ownCnt > 1 and totChg > 0 then
                        local W = (Artemis and Artemis.W) or towstring
                        local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
                        numLabels = numLabels + 1
                        labelText[numLabels] = W(isEn
                            and string.format("Owned: %d / Total Charges: %d", ownCnt, totChg)
                            or  string.format("所持: %d個 / 合計チャージ: %d", ownCnt, totChg))
                        labelColors[numLabels] = { r = 125, g = 225, b = 255 }
                    end
                end
            end
            local usedByHotbar = (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[actId] ~= nil)
            if canRegQty and not wasRegistered and not usedByHotbar then
                UnregisterWindowData(WindowData.ObjectTypeQuantity.Type, actId)
            end
        elseif actType == SystemData.UserAction.TYPE_PLAYER_STATS then
            local W = (Artemis and Artemis.W) or StringToWString
            if (not WindowData or not WindowData.PlayerStatsDataCSV) and UOBuildTableFromCSV then
                pcall(UOBuildTableFromCSV, "Data/GameData/playerstats.csv", "PlayerStatsDataCSV")
            end
            local csvEntry = WindowData and WindowData.PlayerStatsDataCSV and WindowData.PlayerStatsDataCSV[id]
            local jpTitle, valText = nil, nil
            if HotbarSystem and HotbarSystem.GetFormattedStatText then
                jpTitle, valText = HotbarSystem.GetFormattedStatText(id)
            end
            if jpTitle and jpTitle ~= "" then
                numLabels = numLabels + 1
                labelText[numLabels] = W(jpTitle)
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
            elseif csvEntry and csvEntry.tid and csvEntry.tid ~= 0 then
                numLabels = numLabels + 1
                labelText[numLabels] = GetStringFromTid(csvEntry.tid)
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
            end
            if valText and valText ~= "" then
                numLabels = numLabels + 1
                labelText[numLabels] = W("現在値: " .. tostring(valText))
                labelColors[numLabels] = { r = 125, g = 225, b = 255 }
            end
            if csvEntry and csvEntry.detailTid and csvEntry.detailTid ~= 0 then
                numLabels = numLabels + 1
                labelText[numLabels] = GetStringFromTid(csvEntry.detailTid)
                labelColors[numLabels] = ItemProperties.BODY_COLOR
            end
        elseif actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE and ItemProperties.VirtueData and ItemProperties.VirtueData[id] then
            local vEntry = ItemProperties.VirtueData[id]
            if vEntry.nameTid and vEntry.nameTid ~= 0 then
                numLabels = numLabels + 1
                labelText[numLabels] = GetStringFromTid(vEntry.nameTid)
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
            end
            if vEntry.detailTid and vEntry.detailTid ~= 0 and ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
                numLabels = numLabels + 1
                labelText[numLabels] = GetStringFromTid(vEntry.detailTid)
                labelColors[numLabels] = ItemProperties.BODY_COLOR
            end
        elseif actType == SystemData.UserAction.TYPE_MACRO and itemLoc ~= nil and Artemis and Artemis.MacroStudio and Artemis.MacroStudio.PopulateMacroTooltip then
            Artemis.MacroStudio.PopulateMacroTooltip(itemLoc.itemIndex, labelText, labelColors)
        elseif ActionsWindow then
            local actionData = nil
            local spStr = nil
            local slotIconId = 0
            if itemLoc ~= nil and itemLoc.hotbarId ~= nil and itemLoc.itemIndex ~= nil then
                local subIdx = itemLoc.subIndex or 0
                if actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND and UserActionSpeechGetText then
                    local okSp, rawSp = pcall(UserActionSpeechGetText, itemLoc.hotbarId, itemLoc.itemIndex, subIdx)
                    if okSp and rawSp then
                        spStr = (Artemis and Artemis.S and Artemis.S(rawSp)) or WStringToString(rawSp)
                    end
                end
                if UserActionGetIconId then
                    local okIc, rawIc = pcall(UserActionGetIconId, itemLoc.hotbarId, itemLoc.itemIndex, subIdx)
                    if okIc and rawIc then
                        slotIconId = tonumber(rawIc) or 0
                    end
                end
            end
            if ActionsWindow.ResolveActionData then
                actionData = ActionsWindow.ResolveActionData(actType, actId, spStr, slotIconId)
            else
                if actId and actId >= 4000 and ActionsWindow.GetActionDataForID then
                    actionData = ActionsWindow.GetActionDataForID(actId)
                end
                if not actionData and ActionsWindow.GetActionDataForType then
                    actionData = ActionsWindow.GetActionDataForType(actType)
                end
            end
            if actionData ~= nil then
                local W = (Artemis and Artemis.W) or StringToWString
                local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
                local UA = (SystemData and SystemData.UserAction) or {}
                local isOpenDoor = (UA.TYPE_OPEN_DOOR ~= nil and actType == UA.TYPE_OPEN_DOOR)
                local isToggleWar = (UA.TYPE_TOGGLE_WAR_MODE ~= nil and actType == UA.TYPE_TOGGLE_WAR_MODE)
                local isToggleRun = (UA.TYPE_TOGGLE_ALWAYS_RUN ~= nil and actType == UA.TYPE_TOGGLE_ALWAYS_RUN)

                local titleW = nil
                if isOpenDoor then
                    titleW = W(isEn and "Open Door" or "ドアを開ける")
                elseif isToggleWar then
                    titleW = W(isEn and "Toggle War Mode" or "戦闘モードの切り替え")
                elseif isToggleRun then
                    titleW = W(isEn and "Toggle Always Run" or "走る・歩くの切り替え")
                elseif actionData.nameTid ~= nil and actionData.nameTid ~= 0 then
                    titleW = GetStringFromTid(actionData.nameTid)
                elseif actionData.nameString ~= nil and actionData.nameString ~= L"" then
                    titleW = actionData.nameString
                elseif ItemProperties.CurrentItemData.title and ItemProperties.CurrentItemData.title ~= L"" then
                    titleW = ItemProperties.CurrentItemData.title
                end
                if titleW and titleW ~= L"" then
                    numLabels = numLabels + 1
                    labelText[numLabels] = titleW
                    labelColors[numLabels] = ItemProperties.TITLE_COLOR
                end

                local addedShortDesc = false
                if isOpenDoor then
                    numLabels = numLabels + 1
                    labelText[numLabels] = W(isEn and "Opens or closes the door in front of you." or "目の前にある扉や門を開閉します。")
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                    addedShortDesc = true
                elseif isToggleWar then
                    if WindowData and WindowData.PlayerStatus then
                        local inWar = (WindowData.PlayerStatus.InWarMode == true)
                        numLabels = numLabels + 1
                        if inWar then
                            labelText[numLabels] = W(isEn and "Current: War Mode (WAR)" or "現在: 戦闘モード (WAR)")
                            labelColors[numLabels] = { r = 255, g = 105, b = 105 }
                        else
                            labelText[numLabels] = W(isEn and "Current: Peace Mode (PEACE)" or "現在: 平和モード (PEACE)")
                            labelColors[numLabels] = { r = 125, g = 225, b = 255 }
                        end
                    end
                    numLabels = numLabels + 1
                    labelText[numLabels] = W(isEn and "Toggles between War Mode and Peace Mode." or "戦闘モード (War) と平和モード (Peace) を切り替えます。")
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                    addedShortDesc = true
                elseif isToggleRun then
                    if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
                        local isRun = (SystemData.Settings.GameOptions.alwaysRun == true)
                        numLabels = numLabels + 1
                        if isRun then
                            labelText[numLabels] = W(isEn and "Current: Run Mode (Always Run ON)" or "現在: 走るモード (常時走る ON)")
                            labelColors[numLabels] = { r = 115, g = 245, b = 155 }
                        else
                            labelText[numLabels] = W(isEn and "Current: Walk Mode (Always Run OFF)" or "現在: 歩くモード (常時走る OFF)")
                            labelColors[numLabels] = { r = 125, g = 225, b = 255 }
                        end
                    end
                    numLabels = numLabels + 1
                    labelText[numLabels] = W(isEn and "Toggles between Always Run and Walk mode." or "常時走る (Run) と歩く (Walk) を切り替えます。")
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                    addedShortDesc = true
                end

                if not addedShortDesc and ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
                    local bodyW = nil
                    if actionData.detailTid ~= nil and actionData.detailTid ~= 0 then
                        bodyW = GetStringFromTid(actionData.detailTid)
                    elseif actionData.detailString ~= nil and actionData.detailString ~= L"" then
                        bodyW = actionData.detailString
                    elseif ItemProperties.CurrentItemData.body and ItemProperties.CurrentItemData.body ~= L"" then
                        bodyW = ItemProperties.CurrentItemData.body
                    end
                    if bodyW and bodyW ~= L"" then
                        numLabels = numLabels + 1
                        labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(bodyW)) or bodyW
                        labelColors[numLabels] = ItemProperties.BODY_COLOR
                    end
                end
            end
        end

        if itemLoc ~= nil then
            if actType == SystemData.UserAction.TYPE_MACRO and UserActionMacroGetName then
                if not (Artemis and Artemis.MacroStudio and Artemis.MacroStudio.PopulateMacroTooltip) then
                    local macroName = UserActionMacroGetName(itemLoc.hotbarId, itemLoc.itemIndex)
                    if macroName and macroName ~= L"" then
                        numLabels = numLabels + 1
                        labelText[numLabels] = macroName
                        labelColors[numLabels] = (numLabels == 1) and ItemProperties.TITLE_COLOR or ItemProperties.BODY_COLOR
                    end
                end
            elseif actType == SystemData.UserAction.TYPE_DELAY and UserActionDelayGetDelay then
                local delay = UserActionDelayGetDelay(itemLoc.hotbarId, itemLoc.itemIndex, itemLoc.subIndex)
                if delay then
                    numLabels = numLabels + 1
                    labelText[numLabels] = StringToWString(string.format("%.1fs", tonumber(delay) or 0))
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                end
            elseif UserActionIsSpeechType and UserActionSpeechGetText and UserActionIsSpeechType(itemLoc.hotbarId, itemLoc.itemIndex, itemLoc.subIndex) then
                local isInternalCallback = (id and id >= 5000 and ActionsWindow and ActionsWindow.GetActionDataForID and ActionsWindow.GetActionDataForID(id) and ActionsWindow.GetActionDataForID(id).callback ~= nil)
                if not isInternalCallback then
                    local speechText = UserActionSpeechGetText(itemLoc.hotbarId, itemLoc.itemIndex, itemLoc.subIndex)
                    if speechText and speechText ~= L"" then
                        numLabels = numLabels + 1
                        labelText[numLabels] = speechText
                        labelColors[numLabels] = ItemProperties.BODY_COLOR
                    end
                end
            end
        end
    elseif ItemProperties.CurrentItemData.itemType == WindowData.ItemProperties.TYPE_WSTRINGDATA then
        local hasExplicitTitle = (ItemProperties.CurrentItemData.title and ItemProperties.CurrentItemData.title ~= L"")
        if hasExplicitTitle then
            local rawTitle = ItemProperties.CurrentItemData.title
            numLabels = numLabels + 1
            labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(rawTitle)) or rawTitle
            labelColors[numLabels] = ItemProperties.TITLE_COLOR
        end
        local customLines = ItemProperties.CurrentItemData.lines
        local customCols  = ItemProperties.CurrentItemData.lineColors
        if type(customLines) == "table" and #customLines > 0 then
            local W = (Artemis and Artemis.W) or StringToWString
            for li, rawLn in ipairs(customLines) do
                local lw = (type(rawLn) == "wstring" or type(rawLn) == "userdata") and rawLn or W(tostring(rawLn or ""))
                if lw and lw ~= L"" then
                    -- [BUG-048] Guard against callers passing both title=lines[1] and lines={title, ...}
                    if li == 1 and hasExplicitTitle and lw == labelText[1] then
                        if customCols and type(customCols[1]) == "table" then
                            labelColors[1] = customCols[1]
                        end
                    else
                        numLabels = numLabels + 1
                        labelText[numLabels] = lw
                        if customCols and type(customCols[li]) == "table" then
                            labelColors[numLabels] = customCols[li]
                        elseif (not hasExplicitTitle) and #customLines > 1 and li == 1 then
                            labelColors[numLabels] = ItemProperties.TITLE_COLOR
                        else
                            labelColors[numLabels] = ItemProperties.BODY_COLOR
                        end
                    end
                end
            end
        elseif ItemProperties.CurrentItemData.body and ItemProperties.CurrentItemData.body ~= L"" then
            local rawBodyW = ItemProperties.CurrentItemData.body
            if WindowUtils and WindowUtils.translateMarkup and wstring and wstring.find and wstring.find(rawBodyW, L"<") then
                rawBodyW = WindowUtils.translateMarkup(rawBodyW) or rawBodyW
            end
            if wstring and wstring.len and wstring.byte and wstring.sub then
                local bLen = wstring.len(rawBodyW) or 0
                local bLines = {}
                local lineStart = 1
                for ci = 1, bLen do
                    local cp = wstring.byte(rawBodyW, ci)
                    if cp == 10 or cp == 13 then
                        if ci > lineStart then
                            table.insert(bLines, wstring.sub(rawBodyW, lineStart, ci - 1))
                        end
                        lineStart = ci + 1
                    end
                end
                if lineStart <= bLen then
                    table.insert(bLines, wstring.sub(rawBodyW, lineStart, bLen))
                end
                for li, lw in ipairs(bLines) do
                    numLabels = numLabels + 1
                    labelText[numLabels] = lw
                    if (not hasExplicitTitle) and #bLines > 1 and li == 1 then
                        labelColors[numLabels] = ItemProperties.TITLE_COLOR
                    else
                        labelColors[numLabels] = ItemProperties.BODY_COLOR
                    end
                end
            else
                numLabels = numLabels + 1
                labelText[numLabels] = rawBodyW
                labelColors[numLabels] = ItemProperties.BODY_COLOR
            end
        end
    end

    if ItemProperties.CurrentItemData.myTarget and ItemProperties.CurrentItemData.myTarget ~= L"" then
        numLabels = numLabels + 1
        labelText[numLabels] = ItemProperties.CurrentItemData.myTarget
        labelColors[numLabels] = ItemProperties.BODY_COLOR
    end
    if ItemProperties.CurrentItemData.binding and ItemProperties.CurrentItemData.binding ~= L"" then
        numLabels = numLabels + 1
        labelText[numLabels] = ItemProperties.CurrentItemData.binding
        labelColors[numLabels] = ItemProperties.BODY_COLOR
    end

    numLabels = table.getn(labelText)
    if numLabels > 0 and DoesWindowNameExist("ItemProperties") then
        ItemProperties.CreatePropsLabels(numLabels)

        local sc = ItemProperties.FONT_SCALE or 0.78
        local isWStringTip = (ItemProperties.CurrentItemData and WindowData and WindowData.ItemProperties and ItemProperties.CurrentItemData.itemType == WindowData.ItemProperties.TYPE_WSTRINGDATA)
        local maxLinePx = isWStringTip and 380 or 320
        local propWindowWidth = 90
        local curY = 6

        for i = 1, numLabels do
            local labelName = "ItemPropertiesItemLabel" .. i
            local lineW = labelText[i]
            if lineW and GenericGump and GenericGump.DecodeUtf8WString then
                local fixedW = GenericGump.DecodeUtf8WString(lineW)
                if fixedW then lineW = fixedW end
            end
            WindowSetDimensions(labelName, math.floor(maxLinePx / sc + 0.5), 18)
            WindowSetScale(labelName, sc)
            LabelSetText(labelName, lineW)
            LabelSetTextColor(labelName, labelColors[i].r, labelColors[i].g, labelColors[i].b)
            local w, h = LabelGetTextDimensions(labelName)
            local visW = math.ceil((tonumber(w) or 90) * sc)
            local visH = math.ceil((tonumber(h) or 16) * sc)
            WindowClearAnchors(labelName)
            WindowAddAnchor(labelName, "top", "ItemProperties", "top", 0, curY)
            propWindowWidth = math.max(propWindowWidth, visW)
            curY = curY + visH + 2
            WindowSetShowing(labelName, true)
        end

        propWindowWidth = propWindowWidth + 16
        local propWindowHeight = curY + 5
        WindowSetDimensions("ItemProperties", propWindowWidth, propWindowHeight)

        local windowOffset = 16
        local scaleFactor = 1 / (InterfaceCore and InterfaceCore.scale or 1.0)
        local mouseX = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x) or 200
        local mouseY = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y) or 200

        local propWindowX = mouseX - windowOffset - (propWindowWidth / scaleFactor)
        if propWindowX < 0 then
            propWindowX = mouseX + windowOffset
        end
        local propWindowY = mouseY - windowOffset - (propWindowHeight / scaleFactor)
        if propWindowY < 0 then
            propWindowY = mouseY + windowOffset
        end

        local uiX = math.floor(propWindowX * scaleFactor + 0.5)
        local uiY = math.floor(propWindowY * scaleFactor + 0.5)

        WindowClearAnchors("ItemProperties")
        WindowAddAnchor("ItemProperties", "topleft", "Root", "topleft", uiX, uiY)
        WindowSetOffsetFromParent("ItemProperties", uiX, uiY)
        WindowSetShowing("ItemProperties", true)
    elseif DoesWindowNameExist("ItemProperties") then
        WindowSetShowing("ItemProperties", false)
    end
end

-- [BUG-630] Silent OPL Probe API for uncached house-secure sub-containers
-- Strictly non-hover only, never shows "ItemProperties" tooltip window, yields at 0ms on any user hover/drag.
ItemProperties._SilentOplProbeId = ItemProperties._SilentOplProbeId or nil

function ItemProperties.IsUserHoverBusy()
    if not WindowData or not WindowData.ItemProperties then
        return true
    end
    if WindowData.ItemProperties.WorldObject == true or ItemProperties._IsWorldHoverTooltip == true then
        return true
    end
    local curHover = tonumber(WindowData.ItemProperties.CurrentHover) or 0
    local silentId = tonumber(ItemProperties._SilentOplProbeId) or 0
    if curHover ~= 0 and curHover ~= silentId then
        return true
    end
    if DoesWindowNameExist and DoesWindowNameExist("ItemProperties") and WindowGetShowing and WindowGetShowing("ItemProperties") then
        return true
    end
    if ItemProperties.CurrentItemData ~= nil and ItemProperties.CurrentItemData ~= ItemProperties._WorldHoverItemData then
        return true
    end
    if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
        return true
    end
    return false
end

function ItemProperties.StartSilentOplProbe(oid)
    oid = tonumber(oid) or 0
    if oid <= 0 then return false end
    if ItemProperties.IsUserHoverBusy() then return false end
    ItemProperties._SilentOplProbeId       = oid
    WindowData.ItemProperties.WorldObject  = false
    WindowData.ItemProperties.CurrentHover = oid
    WindowData.ItemProperties.CurrentType  = WindowData.ItemProperties.TYPE_ITEM
    return true
end

function ItemProperties.CancelSilentOplProbe(restoreHoverZero)
    local prev = tonumber(ItemProperties._SilentOplProbeId) or 0
    ItemProperties._SilentOplProbeId = nil
    if restoreHoverZero and prev > 0 and WindowData and WindowData.ItemProperties then
        if (tonumber(WindowData.ItemProperties.CurrentHover) or 0) == prev then
            WindowData.ItemProperties.WorldObject  = false
            WindowData.ItemProperties.CurrentHover = 0
            WindowData.ItemProperties.CurrentType  = WindowData.ItemProperties.TYPE_NONE
        end
    end
end

function ItemProperties.SetActiveItem(itemData)
    -- [BUG-630] Immediately yield any active silent OPL probe to user interaction (0ms priority)
    ItemProperties._SilentOplProbeId = nil
    if itemData == nil then
        itemData = {}
    end
    if itemData.actionType == (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_USE_ITEM) then
        itemData.itemType = WindowData.ItemProperties.TYPE_ITEM
    end
    -- BUG-334: Preserve raw itemId and map itemId == 0 for TYPE_ACTION / TYPE_WSTRINGDATA
    -- to a positive reserved sentinel so CurrentHover == 0 unhovered guard never kills it.
    local rawId = tonumber(itemData.itemId) or 0
    local hoverId = rawId
    itemData._rawItemId = rawId
    if WindowData and WindowData.ItemProperties then
        if hoverId == 0 and (
            itemData.itemType == WindowData.ItemProperties.TYPE_ACTION or
            itemData.itemType == WindowData.ItemProperties.TYPE_WSTRINGDATA
        ) then
            hoverId = 990000 + (tonumber(itemData.actionType) or 1)
        end
        itemData._hoverId = hoverId
        ItemProperties._IsWorldHoverTooltip    = false
        ItemProperties._LastWorldHoverId       = 0
        WindowData.ItemProperties.WorldObject  = false
        WindowData.ItemProperties.CurrentHover = hoverId
        WindowData.ItemProperties.CurrentType  = itemData.itemType or WindowData.ItemProperties.TYPE_NONE
        if itemData.itemType == WindowData.ItemProperties.TYPE_ITEM and rawId > 0 then
            if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnItemHovered then
                pcall(Artemis.RunebookManager.OnItemHovered, rawId, nil)
            end
        end
    else
        itemData._hoverId = hoverId
        ItemProperties._IsWorldHoverTooltip = false
        ItemProperties._LastWorldHoverId    = 0
    end
    ItemProperties.CurrentItemData = itemData
    if WindowData and WindowData.ItemProperties and (
        itemData.itemType == WindowData.ItemProperties.TYPE_WSTRINGDATA or
        itemData.itemType == WindowData.ItemProperties.TYPE_ACTION
    ) then
        ItemProperties.UpdateItemPropertiesData()
    end
end

function ItemProperties.GetCurrentWindow()
    if ItemProperties.CurrentItemData then
        return ItemProperties.CurrentItemData.windowName
    end
    return nil
end

function ItemProperties.ClearMouseOverItem()
    -- [BUG-630] Clear silent probe flag on explicit hover clear
    ItemProperties._SilentOplProbeId = nil
    if Artemis and Artemis.EquipPreviewTooltip and Artemis.EquipPreviewTooltip.Hide then
        Artemis.EquipPreviewTooltip.Hide()
    end
    ItemProperties._IsWorldHoverTooltip = false
    ItemProperties._LastWorldHoverId    = 0
    if WindowData and WindowData.ItemProperties then
        WindowData.ItemProperties.WorldObject  = false
        WindowData.ItemProperties.CurrentHover = 0
        WindowData.ItemProperties.CurrentType  = WindowData.ItemProperties.TYPE_NONE
        ResetCustomColorFlags()
    end
    local worldItem = ItemProperties._WorldHoverItemData
    worldItem.itemId = 0
    worldItem.itemType = 0
    worldItem._hoverId = nil
    worldItem._rawItemId = nil
    ItemProperties.CurrentItemData = worldItem
    if DoesWindowNameExist("ItemProperties") then
        WindowSetShowing("ItemProperties", false)
    end
end

ItemProperties.PendingRegisteredProps = ItemProperties.PendingRegisteredProps or {}
ItemProperties.BridgeOwnedProps       = ItemProperties.BridgeOwnedProps or {}
ItemProperties.PendingPropsRetries    = ItemProperties.PendingPropsRetries or {}
ItemProperties.FailedPropsCooldown    = ItemProperties.FailedPropsCooldown or {}
ItemProperties.CachedObjectProps      = ItemProperties.CachedObjectProps or {}
ItemProperties.PinnedHotbarProps      = ItemProperties.PinnedHotbarProps or {}
ItemProperties.LastPropsCacheSweepAt  = ItemProperties.LastPropsCacheSweepAt or 0

local function NowPropsClock()
    if Artemis and Artemis.DataStore and Artemis.DataStore.Now then
        return Artemis.DataStore.Now()
    end
    return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

local function ToUTF8String(val)
    if val == nil then return "" end
    if type(val) == "string" then return val end
    if Artemis and Artemis.S and (type(val) == "wstring" or type(val) == "userdata") then
        return Artemis.S(val)
    end
    if WStringToString and (type(val) == "wstring" or type(val) == "userdata") then
        local ok, s = pcall(WStringToString, val)
        if ok and type(s) == "string" then return s end
    end
    return tostring(val)
end

function ItemProperties.PinHotbarObjectProps(slotKey, objectId)
    if not slotKey or slotKey == "" then return end
    local newOid = tonumber(objectId) or 0
    local oldOid = ItemProperties.PinnedHotbarProps[slotKey]
    if oldOid == newOid then
        return
    end
    ItemProperties.PinnedHotbarProps[slotKey] = (newOid > 0) and newOid or nil
    if oldOid and oldOid > 0 and not ItemProperties.IsPinnedObjectProps(oldOid) then
        if WindowData and WindowData.ItemProperties and WindowData.ItemProperties.CurrentHover ~= oldOid and UnregisterWindowData then
            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oldOid)
        end
        ItemProperties.PendingRegisteredProps[oldOid] = nil
        ItemProperties.BridgeOwnedProps[oldOid] = nil
        ItemProperties.PendingPropsRetries[oldOid] = nil
    end
end

function ItemProperties.UnpinHotbarObjectProps(slotKey)
    ItemProperties.PinHotbarObjectProps(slotKey, 0)
end

function ItemProperties.IsPinnedObjectProps(objectId)
    local oid = tonumber(objectId) or 0
    if oid <= 0 or not ItemProperties.PinnedHotbarProps then return false end
    for _, pinnedId in pairs(ItemProperties.PinnedHotbarProps) do
        if pinnedId == oid then
            return true
        end
    end
    return false
end

function ItemProperties.InvalidateObjectPropsCache(objectId, forceReregister)
    local oid = tonumber(objectId) or 0
    if oid <= 0 then return end
    ItemProperties.CachedObjectProps[oid] = nil
    ItemProperties.PendingRegisteredProps[oid] = nil
    ItemProperties.BridgeOwnedProps[oid] = nil
    ItemProperties.PendingPropsRetries[oid] = nil
    ItemProperties.FailedPropsCooldown[oid] = nil
    if ItemProperties._HotbarDisplayInfoCache then
        ItemProperties._HotbarDisplayInfoCache[oid] = nil
    end
    if forceReregister and WindowData and WindowData.ItemProperties then
        local isHovered = (WindowData.ItemProperties.CurrentHover == oid)
        if not isHovered and WindowData.ItemProperties[oid] and UnregisterWindowData then
            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
        end
        if RegisterWindowData and forceReregister == "reopen" then
            pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
            ItemProperties.PendingRegisteredProps[oid] = NowPropsClock()
            ItemProperties.BridgeOwnedProps[oid] = true
        end
    end
end

local function ClonePropsDataSnapshot(data)
    if type(data) ~= "table" then return nil end
    local copy = {}
    if type(data.PropertiesList) == "table" then
        local pl = {}
        for i = 1, #data.PropertiesList do pl[i] = data.PropertiesList[i] end
        copy.PropertiesList = pl
    end
    if type(data.PropertiesTids) == "table" then
        local pt = {}
        for i = 1, #data.PropertiesTids do pt[i] = data.PropertiesTids[i] end
        copy.PropertiesTids = pt
    end
    if type(data.PropertiesTidsParams) == "table" then
        local pp = {}
        for i = 1, #data.PropertiesTidsParams do pp[i] = data.PropertiesTidsParams[i] end
        copy.PropertiesTidsParams = pp
    end
    if type(data.PropertiesStrings) == "table" then
        local ps = {}
        for i = 1, #data.PropertiesStrings do ps[i] = data.PropertiesStrings[i] end
        copy.PropertiesStrings = ps
    end
    if type(data.ColorList) == "table" then
        local cl = {}
        for k, v in pairs(data.ColorList) do cl[k] = v end
        copy.ColorList = cl
    end
    return copy
end

function ItemProperties.CacheObjectPropsSnapshot(objectId, liveProps)
    local oid = tonumber(objectId) or 0
    if oid <= 0 or type(liveProps) ~= "table" then return nil end
    if not ((liveProps.PropertiesTids and #liveProps.PropertiesTids > 0)
        or (liveProps.PropertiesStrings and #liveProps.PropertiesStrings > 0)
        or (liveProps.PropertiesList and #liveProps.PropertiesList > 0)) then
        return nil
    end
    local snap = ClonePropsDataSnapshot(liveProps)
    if snap then
        ItemProperties.CachedObjectProps[oid] = {
            data = snap,
            time = NowPropsClock(),
        }
    end
    return snap
end

local MAX_OPL_REREQUEST_RETRIES = 3

function ItemProperties.GetObjectPropertiesArray(objectId, caller)
    if not objectId or objectId == 0 or not WindowData or not WindowData.ItemProperties then
        return nil
    end

    local now = NowPropsClock()
    if (now - (ItemProperties.LastPropsCacheSweepAt or 0)) >= 12.0 then
        ItemProperties.LastPropsCacheSweepAt = now
        for cid, entry in pairs(ItemProperties.CachedObjectProps) do
            local maxAge = (DoesPlayerHaveItem and DoesPlayerHaveItem(cid)) and 360.0 or 15.0
            if not entry or (now - (entry.time or 0)) > maxAge then
                ItemProperties.CachedObjectProps[cid] = nil
            end
        end
        -- [BUG-572] Safely release >10s expired PendingRegisteredProps & purge stale retry/cooldown records
        for pid, since in pairs(ItemProperties.PendingRegisteredProps) do
            if (now - (tonumber(since) or 0)) > 10.0 then
                local wasOwned = (ItemProperties.BridgeOwnedProps[pid] == true)
                ItemProperties.PendingRegisteredProps[pid] = nil
                ItemProperties.BridgeOwnedProps[pid] = nil
                ItemProperties.PendingPropsRetries[pid] = nil
                if wasOwned and UnregisterWindowData then
                    local pHov = (WindowData.ItemProperties.CurrentHover == pid)
                    local pPin = ItemProperties.IsPinnedObjectProps(pid)
                        or (Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.IsPinnedOplMap and Artemis.TreasureHuntNavi.IsPinnedOplMap(pid) == true)
                    local pChg = (ContainerWindow and ContainerWindow.ChargeInFlight and ContainerWindow.ChargeInFlight[pid] ~= nil)
                    if not pHov and not pPin and not pChg then
                        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, pid)
                    end
                end
            end
        end
        for fid, expAt in pairs(ItemProperties.FailedPropsCooldown) do
            if now >= (tonumber(expAt) or 0) then
                ItemProperties.FailedPropsCooldown[fid] = nil
            end
        end
        -- [BUG-404] Evict stale non-owned entries from _HotbarDisplayInfoCache to prevent VA/heap growth
        if ItemProperties._HotbarDisplayInfoCache then
            for cid, _ in pairs(ItemProperties._HotbarDisplayInfoCache) do
                if not ItemProperties.CachedObjectProps[cid]
                    and not (WindowData.ItemProperties and WindowData.ItemProperties[cid])
                    and not (DoesPlayerHaveItem and DoesPlayerHaveItem(cid))
                then
                    ItemProperties._HotbarDisplayInfoCache[cid] = nil
                end
            end
        end
    end

    local isHovered = (WindowData.ItemProperties.CurrentHover == objectId)
    local isPinned  = ItemProperties.IsPinnedObjectProps(objectId)
        or (Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.IsPinnedOplMap and Artemis.TreasureHuntNavi.IsPinnedOplMap(objectId) == true)
    local cached = ItemProperties.CachedObjectProps[objectId]
    local curRaw = WindowData.ItemProperties[objectId]
    local hasPopulatedProps = (curRaw ~= nil) and (
        (curRaw.PropertiesTids ~= nil and #curRaw.PropertiesTids > 0)
        or (curRaw.PropertiesStrings ~= nil and #curRaw.PropertiesStrings > 0)
        or (curRaw.PropertiesList ~= nil and #curRaw.PropertiesList > 0)
    )
    local cacheTTL = isPinned and 1.2 or ((DoesPlayerHaveItem and DoesPlayerHaveItem(objectId)) and 300.0 or 12.0)
    -- BUG-018: Return valid TTL snapshot without bypassing cache or cloning 4 tables every 50ms
    if cached and cached.data and (now - (cached.time or 0)) <= cacheTTL and not isHovered then
        return cached.data
    end

    -- BUG-345 / BUG-572: Distinguish subscriptions newly created by this bridge (ownedByBridge=true)
    -- from live subscriptions already owned by external modules (e.g., ContainerWindow.Initialize),
    -- and cap 1.0s re-requests to MAX_OPL_REREQUEST_RETRIES (3) so unreachable IDs never re-request forever.
    local pendingSince  = tonumber(ItemProperties.PendingRegisteredProps[objectId])
    local ownedByBridge = (ItemProperties.BridgeOwnedProps[objectId] == true)
    local cooldownUntil = tonumber(ItemProperties.FailedPropsCooldown[objectId]) or 0
    if cooldownUntil > 0 and now >= cooldownUntil then
        ItemProperties.FailedPropsCooldown[objectId] = nil
        cooldownUntil = 0
    end
    if not curRaw then
        if cooldownUntil <= now then
            pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
            ItemProperties.PendingRegisteredProps[objectId] = now
            ItemProperties.BridgeOwnedProps[objectId] = true
            ItemProperties.PendingPropsRetries[objectId] = 0
            ownedByBridge = true
        end
    elseif not hasPopulatedProps then
        if not pendingSince then
            ItemProperties.PendingRegisteredProps[objectId] = now
        elseif (now - pendingSince) >= 1.0 and not isHovered then
            local retries = tonumber(ItemProperties.PendingPropsRetries[objectId]) or 0
            if retries < MAX_OPL_REREQUEST_RETRIES then
                -- Re-request OPL (Packet 0xD6) up to 3 times if WindowData.ItemProperties[objectId] remained empty for >= 1.0s
                -- Preserve original ownership flag so externally owned containers remain live-subscribed
                ItemProperties.PendingPropsRetries[objectId] = retries + 1
                if UnregisterWindowData then
                    pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
                end
                pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
                ItemProperties.PendingRegisteredProps[objectId] = now
                ItemProperties.BridgeOwnedProps[objectId] = ownedByBridge and true or nil
            else
                -- Retry budget exhausted: stop re-requesting and release if bridge-owned
                ItemProperties.PendingRegisteredProps[objectId] = nil
                ItemProperties.PendingPropsRetries[objectId] = nil
                ItemProperties.FailedPropsCooldown[objectId] = now + 10.0
                if ownedByBridge then
                    ItemProperties.BridgeOwnedProps[objectId] = nil
                    local inCharge = (ContainerWindow and ContainerWindow.ChargeInFlight and ContainerWindow.ChargeInFlight[objectId] ~= nil)
                    if not isPinned and not inCharge and UnregisterWindowData then
                        pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
                    end
                end
            end
        end
    end
    local data = WindowData.ItemProperties[objectId]
    if data and ((data.PropertiesTids and #data.PropertiesTids > 0) or (data.PropertiesList and #data.PropertiesList > 0)) then
        local snap = ClonePropsDataSnapshot(data)
        if snap then
            ItemProperties.CachedObjectProps[objectId] = {
                data = snap,
                time = now,
            }
            if IsMobile and IsMobile(objectId) and snap.PropertiesList and snap.PropertiesList[1]
                and Artemis and Artemis.DataStore and Artemis.DataStore.RecordMobileMeta then
                local firstLine = snap.PropertiesList[1]
                if WindowUtils and WindowUtils.translateMarkup then
                    firstLine = WindowUtils.translateMarkup(firstLine)
                end
                Artemis.DataStore.RecordMobileMeta(objectId, firstLine)
            end
            -- [BUG-321] Immediately recover timed-out ContainerFilter/ContainerSearch item when snapshot is cached
            local cf = Artemis and Artemis.ContainerFilter
            if cf and cf.ParsedCache and cf.ParsedCache[objectId] and cf.ParsedCache[objectId].oplTimedOut and cf.NotifyLiveOplArrived then
                pcall(cf.NotifyLiveOplArrived, objectId, snap)
            end
        end
        if ownedByBridge and not isHovered and not isPinned then
            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
        end
        ItemProperties.PendingRegisteredProps[objectId] = nil
        ItemProperties.BridgeOwnedProps[objectId] = nil
        ItemProperties.PendingPropsRetries[objectId] = nil
        ItemProperties.FailedPropsCooldown[objectId] = nil
        return snap or data
    end
    return (cached and cached.data) or data or nil
end

function ItemProperties.GetObjectProperties(objectId, number, caller)
    if not objectId or objectId == 0 then
        return nil
    end
    local data = ItemProperties.GetObjectPropertiesArray(objectId, caller or "ItemProperties.GetObjectProperties")
    if data and data.PropertiesList and #data.PropertiesList > 0 then
        local props = data.PropertiesList
        if type(number) == "number" then
            local line = props[number]
            if not line then
                return nil
            end
            if WindowUtils and WindowUtils.translateMarkup then
                return WindowUtils.translateMarkup(line)
            end
            return line
        elseif number == "last" then
            local line = props[#props]
            if not line then
                return nil
            end
            if WindowUtils and WindowUtils.translateMarkup then
                return WindowUtils.translateMarkup(line)
            end
            return line
        end
        return props
    end
    return nil
end

function ItemProperties.BuildParamsArray(propertiesData)
    if not propertiesData or not propertiesData.PropertiesTidsParams then
        return nil
    end
    local params = {}
    local tid = nil
    for i = 1, #propertiesData.PropertiesTidsParams do
        local entry = propertiesData.PropertiesTidsParams[i]
        local entryStr = ToUTF8String(entry)
        if string.sub(entryStr, 1, 1) == "@" then
            tid = tonumber(string.sub(entryStr, 2))
            if tid ~= nil then
                params[tid] = {}
            end
        elseif entry and (type(entry) == "wstring" or type(entry) == "userdata") and wstring and wstring.find and wstring.find(entry, L"@") then
            local tidStr = ToUTF8String(wstring.gsub(entry, L"@", L""))
            tid = tonumber(tidStr)
            if tid ~= nil then
                params[tid] = {}
            end
        elseif tid ~= nil and params[tid] then
            table.insert(params[tid], entry)
        end
    end
    return params
end

function ItemProperties.GetObjectPropertiesTid(objectId, number, caller)
    local data = ItemProperties.GetObjectPropertiesArray(objectId, caller)
    if data and data.PropertiesTids then
        if number and tonumber(number) then
            return { data.PropertiesTids[number] }
        end
        return data.PropertiesTids
    end
    return nil
end

function ItemProperties.GetObjectPropertiesTidParams(objectId, tid, caller)
    local data = ItemProperties.GetObjectPropertiesArray(objectId, caller)
    if data then
        local params = ItemProperties.BuildParamsArray(data)
        if params then
            return params[tid]
        end
    end
    return nil
end

-- Equipment Property TIDs (Weapons, Armor, Clothing, Shields, Accessories, Spellbooks)
ItemProperties.EquipmentTids = {
    [1060639] = true, -- durability ~1_val~ / ~2_val~ (耐久性)
    [1061166] = true, -- durability
    [1061170] = true, -- strength requirement ~1_val~ (装備STR)
    [1061178] = true, -- dexterity requirement
    [1061179] = true, -- intelligence requirement
    [1070722] = true, -- stat requirement
    [1061167] = true, -- weapon speed (速度)
    [1061168] = true, -- weapon damage (武器ダメージ)
    [1061169] = true, -- range (射程)
    [1061171] = true, -- two-handed weapon (両手武器)
    [1061824] = true, -- one-handed weapon (片手武器)
    [1061172] = true, -- skill required: swordsmanship (剣術)
    [1061173] = true, -- skill required: mace fighting (棍術)
    [1061174] = true, -- skill required: fencing (槍術)
    [1061175] = true, -- skill required: archery (弓術)
    [1112075] = true, -- skill required: throwing (投擲)
    [1060445] = true, -- cold resist (冷気抵抗)
    [1060446] = true, -- energy resist (エネルギー抵抗)
    [1060447] = true, -- fire resist (炎抵抗)
    [1060448] = true, -- physical resist (物理抵抗)
    [1060449] = true, -- poison resist (毒抵抗)
    [1061682] = true, -- insured (保険)
    -- BUG-387: Excluded [1050043] (crafted by / 銘) & [1060636] (exceptional / 高品質) so crafted tools are NOT misclassified as equipment
    [1042886] = true, -- ~1_NUMBERS_OF_SPELLS~ Spells (魔法数)
    [1111709] = true, -- Gargoyles Only
    [1075086] = true, -- Elves Only
    [1060482] = true, -- spell channeling (魔道武器)
}

local function IsTranscendenceScrollName(rawName)
    if not rawName or rawName == "" then return false end
    if string.find(rawName, "超越のスクロール", 1, true) then
        return true
    end
    if string.find(string.lower(rawName), "scroll of transcendence", 1, true) then
        return true
    end
    return false
end

function ItemProperties.IsKnownConsumableOrStackable(itemObj, objTypeOverride)
    local objType = tonumber(objTypeOverride) or (itemObj and tonumber(itemObj.objectType)) or 0
    local qty     = (itemObj and tonumber(itemObj.quantity)) or 1
    if qty > 1 then
        return true
    end
    if objType == 3617 or objType == 3817 -- Bandages
        or objType == 3821 or objType == 3824 -- Gold
        or objType == 3834 -- Recall / Gate Scroll
        or objType == 3903 or objType == 7163 -- Arrows / Bolts
        or objType == 12248 or objType == 12247 -- Enchanted Apple / Grapes of Wrath
        or objType == 4129 -- Orange / Trinsic Petals
        or objType == 9900 -- Bola
        or objType == 10248 or objType == 10249 -- Smoke Bomb / Egg Bomb
        or (objType >= 3846 and objType <= 3854) -- Potions
        or (objType >= 3962 and objType <= 3985) -- Reagents
        or (objType >= 7981 and objType <= 8044) -- Spell Scrolls
    then
        return true
    end
    local hueId = tonumber(itemObj and itemObj.hueId) or 0
    -- [BUG-404] Never pre-skip Scroll of Transcendence (objType 5359 + hue 1168) even if item name is not yet populated
    if objType == 5359 and hueId == 1168 then
        return false
    end
    local rawName = (itemObj and itemObj.name and ToUTF8String(itemObj.name)) or ""
    if rawName ~= "" then
        -- BUG-396: Never pre-skip Scroll of Transcendence (objType 5359) so OPL skill points (0.1-5.0) can be probed
        if IsTranscendenceScrollName(rawName) then
            return false
        end
        if string.find(rawName, "ポーション", 1, true)
            or string.find(rawName, "包帯", 1, true)
            or string.find(rawName, "スクロール", 1, true)
            or string.find(rawName, "矢", 1, true)
            or string.find(rawName, "ボルト", 1, true)
            or string.find(rawName, "リンゴ", 1, true)
            or string.find(rawName, "ブドウ", 1, true)
            or string.find(rawName, "ボーラ", 1, true)
            or string.find(rawName, "煙玉", 1, true)
            or string.find(rawName, "Potion", 1, true)
            or string.find(rawName, "Bandage", 1, true)
            or string.find(rawName, "Scroll", 1, true)
            or string.find(rawName, "Arrow", 1, true)
            or string.find(rawName, "Bolt", 1, true)
        then
            return true
        end
    end
    return false
end

-- BUG-018: Pre-compile JP/EN OPL keywords once (0 runtime Artemis.W() calls inside hotbar loops)
ItemProperties._HotbarDisplayInfoCache = ItemProperties._HotbarDisplayInfoCache or {}
local _KW_READY = false
local _EQ_KW_JP_W = nil
local _EQ_KW_EN_W = {
    L"axe", L"sword", L"katana", L"kryss", L"spear", L"bow", L"mace", L"maul", L"hammer",
    L"dagger", L"staff", L"halberd", L"bardiche", L"boots", L"shoes", L"sandals", L"robe",
    L"cloak", L"cape", L"hat", L"helm", L"tunic", L"leggings", L"gloves", L"arms", L"gorget",
    L"shield", L"buckler", L"ring", L"bracelet", L"earrings", L"necklace", L"talisman", L"spellbook"
}
local _CHG_JP_CHARGE_W, _CHG_JP_CHGTIME_W
local _CHG_JP_OTHER_W = nil
local _EQUIP_LINE_JP_W = nil
local _EQUIP_LINE_EN_W = {
    L"durability", L"strength requirement", L"weapon damage", L"physical resist", L"skill required"
}

local function EnsureHotbarKeywordCache()
    if _KW_READY then return end
    local W = (Artemis and Artemis.W) or towstring
    local rawEq = {
        "斧", "大斧", "剣", "刀", "槍", "弓", "クロスボウ", "メイス", "ハンマー", "ダガー",
        "スタッフ", "ハルバード", "バルディッシュ", "ブーツ", "シューズ", "サンダル", "ローブ",
        "クローク", "マント", "ハット", "ヘルム", "キャップ", "チュニック", "レギンス", "グローブ",
        "アーム", "ゴージェット", "シールド", "バックラー", "リング", "ブレスレット", "イヤリング",
        "ネックレス", "タリスマン", "スペルブック", "サッシュ", "エプロン", "スカート", "キルト", "シャツ"
    }
    _EQ_KW_JP_W = {}
    for i = 1, #rawEq do _EQ_KW_JP_W[i] = W(rawEq[i]) end

    _CHG_JP_CHARGE_W  = W("チャージ")
    _CHG_JP_CHGTIME_W = W("チャージ時間")
    _CHG_JP_OTHER_W   = { W("使用回数"), W("残回数"), W("花びら") }

    local rawLineEq = {
        "装備STR", "耐久性", "武器ダメージ", "物理抵抗", "炎抵抗", "冷気抵抗",
        "毒抵抗", "エネルギー抵抗", "両手武器", "片手武器", "必要スキル",
        "保険", "魔法数"
    }
    _EQUIP_LINE_JP_W = {}
    for i = 1, #rawLineEq do _EQUIP_LINE_JP_W[i] = W(rawLineEq[i]) end
    _KW_READY = true
end

function ItemProperties.IsEquipmentByNameOrType(itemObj, firstPropLineW)
    if ItemProperties.IsKnownConsumableOrStackable(itemObj) then
        return false
    end
    EnsureHotbarKeywordCache()
    local nameW = firstPropLineW or (itemObj and itemObj.name) or nil
    if nameW and (type(nameW) == "wstring" or type(nameW) == "userdata") and wstring and wstring.find then
        for i = 1, #_EQ_KW_JP_W do
            if wstring.find(nameW, _EQ_KW_JP_W[i]) then
                return true
            end
        end
        local lowW = wstring.lower(nameW)
        for i = 1, #_EQ_KW_EN_W do
            if wstring.find(lowW, _EQ_KW_EN_W[i]) then
                return true
            end
        end
    end
    return false
end

local function IsNinjaBeltObjType(oType)
    oType = tonumber(oType) or 0
    return oType == 10128 or oType == 10203
end

local function IsFukiyaObjType(oType)
    oType = tonumber(oType) or 0
    return oType == 10154 or oType == 10229
end

local VENDOR_PRICE_LINE_TIDS = {
    [1043304] = true, [1043305] = true, [1043306] = true, [1043307] = true, [1062468] = true,
}

-- [BUG-562] Shared Quiver Ammo & First Aid Belt Count / Weight-Estimate Helpers
-- Single source of truth shared by ContainerManager, PaperdollManager, and HotbarSystem.
local QUIVER_OBJ_TYPES = {
    [11010] = true,
    [11011] = true,
    [12215] = true,
    [12657] = true,
}

local function ParseLeadingNumberToken(str)
    if type(str) ~= "string" or str == "" then
        return nil
    end
    local trimmed = str:gsub("^%s+", "")
    if string.sub(trimmed, 1, 1) == "#" then
        return nil -- Cliloc reference token, not a quantity
    end
    local digits = string.match(trimmed, "^([%d,]+)")
    if not digits then
        return nil
    end
    return tonumber((digits:gsub(",", "")))
end

function ItemProperties.IsQuiverItem(itemObj, props)
    local ot = tonumber(itemObj and itemObj.objectType) or 0
    if ot > 0 and QUIVER_OBJ_TYPES[ot] then
        return true
    end
    local nameW = (itemObj and itemObj.name) or (props and props.PropertiesList and props.PropertiesList[1]) or nil
    if nameW and nameW ~= L"" then
        local s = ToUTF8String(nameW)
        if s ~= "" then
            local low = string.lower(s)
            if string.find(low, "quiver", 1, true) or string.find(s, "矢筒", 1, true) then -- loc-skip:opl-match
                return true
            end
        end
    end
    if props and type(props.PropertiesTids) == "table" then
        for i = 1, #props.PropertiesTids do
            local tid = tonumber(props.PropertiesTids[i]) or 0
            if tid == 1075085 or tid == 1075265 or tid == 1075266 or tid == 1075208 then
                return true
            end
        end
    end
    if props and type(props.PropertiesList) == "table" then
        for i = 1, #props.PropertiesList do
            local lineW = props.PropertiesList[i]
            if lineW and lineW ~= L"" then
                local s = ToUTF8String((WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(lineW)) or lineW)
                local low = string.lower(s)
                if string.find(s, "矢弾", 1, true) -- loc-skip:opl-match
                    or string.find(low, "ammo:", 1, true)
                    or string.find(low, "lower ammo cost", 1, true)
                then
                    return true
                end
            end
        end
    end
    return false
end

function ItemProperties.IsFirstAidBeltItem(itemObj, props)
    local nameW = (itemObj and itemObj.name) or (props and props.PropertiesList and props.PropertiesList[1]) or nil
    if nameW and nameW ~= L"" then
        local s = ToUTF8String(nameW)
        if s ~= "" then
            local low = string.lower(s)
            if string.find(low, "first aid belt", 1, true) or string.find(s, "応急処置ベルト", 1, true) then -- loc-skip:opl-match
                return true
            end
        end
    end
    if props and type(props.PropertiesList) == "table" then
        for i = 1, #props.PropertiesList do
            local lineW = props.PropertiesList[i]
            if lineW and lineW ~= L"" then
                local s = ToUTF8String((WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(lineW)) or lineW)
                local low = string.lower(s)
                if string.find(low, "first aid belt", 1, true)
                    or string.find(s, "応急処置ベルト", 1, true) -- loc-skip:opl-match
                    or string.find(s, "包帯による回復ボーナス", 1, true) -- loc-skip:opl-match
                    or string.find(low, "bandage healing bonus", 1, true)
                then
                    return true
                end
            end
        end
    end
    return false
end

function ItemProperties.ExtractContainerMetaFromProps(props, itemObj)
    local meta = {
        isQuiver       = ItemProperties.IsQuiverItem(itemObj, props),
        isFirstAidBelt = ItemProperties.IsFirstAidBeltItem(itemObj, props),
        ammoQty        = nil,
        contQty        = nil,
        contWeight     = nil,
    }
    if not props then
        return meta
    end

    -- 1. Priority 1 for Quiver Ammo: PropertiesList localized lines ("矢弾: 232/500 (矢)" / "Ammo: 150/500 (Bolt)")
    if type(props.PropertiesList) == "table" then
        for i = 1, #props.PropertiesList do
            local lineW = props.PropertiesList[i]
            if lineW and lineW ~= L"" then
                local cleanW = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(lineW)) or lineW
                local s = ToUTF8String(cleanW)
                if s ~= "" then
                    if meta.ammoQty == nil then
                        local mJp = string.match(s, "矢弾[:：]%s*([%d,]+)%s*/") -- loc-skip:opl-match
                        local mEn = string.match(s, "[Aa]mmo[:：]%s*([%d,]+)%s*/")
                        local hit = mJp or mEn
                        if hit then
                            local q = tonumber((hit:gsub(",", "")))
                            if q ~= nil then
                                meta.ammoQty = q
                                meta.isQuiver = true
                            end
                        end
                    end
                    if meta.contQty == nil then
                        local cJp = string.match(s, "内容[:：]%s*([%d,]+)%s*/") or string.match(s, "中身[:：]%s*([%d,]+)%s*/") -- loc-skip:opl-match
                        local cEn = string.match(s, "[Cc]ontents[:：]%s*([%d,]+)%s*/")
                        local cHit = cJp or cEn
                        if cHit then
                            meta.contQty = tonumber((cHit:gsub(",", "")))
                        end
                    end
                    if meta.contWeight == nil then
                        local wJp = string.match(s, "重量[:：]%s*([%d,]+)%s*/") -- loc-skip:opl-match
                        local wEn = string.match(s, "([%d,]+)%s*/%s*[%d,]+%s*[Ss]tones?")
                            or string.match(s, ",%s*([%d,]+)%s*[Ss]tones?")
                        local wHit = wJp or wEn
                        if wHit then
                            meta.contWeight = tonumber((wHit:gsub(",", "")))
                        end
                    end
                end
            end
        end
    end

    -- 2. Scan PropertiesTidsParams for Ammo TIDs (1075085/1075265/1075266) and Container Contents/Weight TIDs
    local rawParams = props.PropertiesTidsParams
    if type(rawParams) == "table" then
        for i = 1, #rawParams do
            local pStr = ToUTF8String(rawParams[i])
            if string.sub(pStr, 1, 1) == "@" then
                local tidNum = tonumber(string.sub(pStr, 2))
                if tidNum == 1075085 or tidNum == 1075265 or tidNum == 1075266 then
                    meta.isQuiver = true
                    if meta.ammoQty == nil then
                        local q = ParseLeadingNumberToken(ToUTF8String(rawParams[i + 1] or ""))
                            or ParseLeadingNumberToken(ToUTF8String(rawParams[i + 2] or ""))
                        if q ~= nil then
                            meta.ammoQty = q
                        end
                    end
                elseif tidNum == 1072241 or tidNum == 1073841 then
                    local q = ParseLeadingNumberToken(ToUTF8String(rawParams[i + 1] or ""))
                    if q ~= nil and meta.contQty == nil then
                        meta.contQty = q
                    end
                    local w = ParseLeadingNumberToken(ToUTF8String(rawParams[i + 3] or ""))
                    if w ~= nil and meta.contWeight == nil then
                        meta.contWeight = w
                    end
                elseif tidNum == 1073839 or tidNum == 1073840 then
                    local q = ParseLeadingNumberToken(ToUTF8String(rawParams[i + 1] or ""))
                    if q ~= nil and meta.contQty == nil then
                        meta.contQty = q
                    end
                    local w = ParseLeadingNumberToken(ToUTF8String(rawParams[i + 2] or ""))
                    if w ~= nil and meta.contWeight == nil then
                        meta.contWeight = w
                    end
                end
            end
        end
    end

    -- 3. BuildParamsArray fallback for contQty
    if meta.contQty == nil and ItemProperties.BuildParamsArray and ItemPropertiesInfo and ItemPropertiesInfo.QuantityTid and type(props.PropertiesTids) == "table" then
        local pMap = ItemProperties.BuildParamsArray(props)
        if pMap then
            for j = 1, #props.PropertiesTids do
                local tid = tonumber(props.PropertiesTids[j]) or 0
                local qTok = ItemPropertiesInfo.QuantityTid[tid]
                if qTok and pMap[tid] and pMap[tid][qTok] then
                    local q = ParseLeadingNumberToken(ToUTF8String(pMap[tid][qTok]))
                    if q ~= nil then
                        meta.contQty = q
                        break
                    end
                end
            end
        end
    end

    return meta
end

function ItemProperties.SumLiveOrSnapshotContainerQuantity(objectId, liveOnly)
    objectId = tonumber(objectId) or 0
    if objectId <= 0 then
        return nil
    end

    -- 1. Live WindowData.ContainerWindow[objectId]
    local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
    if cData and (cData.ContainedItems ~= nil or cData.numItems ~= nil) then
        local num = tonumber(cData.numItems) or (type(cData.ContainedItems) == "table" and #cData.ContainedItems) or 0
        if num == 0 then
            return 0
        end
        if type(cData.ContainedItems) == "table" then
            local total = 0
            for k = 1, num do
                local ent = cData.ContainedItems[k]
                local cid = ent and tonumber(ent.objectId) or 0
                local obj = (cid > 0 and WindowData.ObjectInfo) and WindowData.ObjectInfo[cid] or nil
                local q = (obj and tonumber(obj.quantity))
                    or (cid > 0 and ContainerWindow and ContainerWindow.KnownSubBagItemMeta and ContainerWindow.KnownSubBagItemMeta[cid] and tonumber(ContainerWindow.KnownSubBagItemMeta[cid].quantity))
                    or 1
                if q <= 0 then q = 1 end
                total = total + q
            end
            return total
        end
    end

    if liveOnly then
        return nil
    end

    -- 2. Snapshot ContainerWindow.KnownPlayerSubBagItems[objectId]
    local snap = ContainerWindow and ContainerWindow.KnownPlayerSubBagItems and ContainerWindow.KnownPlayerSubBagItems[objectId]
    if type(snap) == "table" then
        if #snap == 0 then
            return 0
        end
        local total = 0
        local metaTbl = ContainerWindow.KnownSubBagItemMeta or {}
        for i = 1, #snap do
            local cid = tonumber(snap[i]) or 0
            if cid > 0 then
                local obj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[cid]
                local q = (obj and tonumber(obj.quantity))
                    or (metaTbl[cid] and tonumber(metaTbl[cid].quantity))
                    or 1
                if q <= 0 then q = 1 end
                total = total + q
            end
        end
        return total
    end

    return nil
end

-- Returns: countNum (number|nil), displayText (string|nil, e.g. "~320"), kind ("quiver"|"first_aid_belt"|"container"|nil)
function ItemProperties.ResolveSpecialContainerCount(objectId, props, itemObj)
    objectId = tonumber(objectId) or 0
    local meta = ItemProperties.ExtractContainerMetaFromProps(props, itemObj)

    -- 1. Quiver (Serpent Skin Quiver, Elven Quiver, Quiver of Infinity, etc.)
    if meta.isQuiver or meta.ammoQty ~= nil then
        local isOpen = (objectId > 0 and ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId] ~= nil)
        if isOpen then
            local liveSum = ItemProperties.SumLiveOrSnapshotContainerQuantity(objectId, true)
            if liveSum ~= nil then
                return liveSum, nil, "quiver"
            end
        end
        if meta.ammoQty ~= nil then
            return meta.ammoQty, nil, "quiver"
        end
        if meta.contQty == 0 then
            return 0, nil, "quiver"
        end
        local snapSum = ItemProperties.SumLiveOrSnapshotContainerQuantity(objectId, false)
        if snapSum ~= nil then
            return snapSum, nil, "quiver"
        end
        return nil, nil, "quiver"
    end

    -- 2. First Aid Belt (Plan A: exact count when loaded, weight*10 "~N" estimate when unloaded, 0 when empty)
    if meta.isFirstAidBelt then
        local liveOrSnap = ItemProperties.SumLiveOrSnapshotContainerQuantity(objectId, false)
        if liveOrSnap ~= nil then
            return liveOrSnap, nil, "first_aid_belt"
        end
        if meta.contQty == 0 then
            return 0, nil, "first_aid_belt"
        end
        if meta.contQty ~= nil and meta.contQty >= 1 and meta.contWeight ~= nil and meta.contWeight > 0 then
            local est = meta.contWeight * 10
            return est, "~" .. tostring(est), "first_aid_belt"
        end
        return nil, nil, "first_aid_belt"
    end

    -- 3. Regular Sub-Container (Bag / Pouch / Box / Chest)
    if objectId > 0 and ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId]
        and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
        and WindowData.ContainerWindow[objectId].numItems ~= nil
    then
        return tonumber(WindowData.ContainerWindow[objectId].numItems), nil, "container"
    end
    if meta.contQty ~= nil then
        return meta.contQty, nil, "container"
    end
    return nil, nil, nil
end

function ItemProperties.ParseHotbarDisplayInfoFromProps(objectId, props, itemObj)
    local info = {
        ready               = false,
        itemName            = nil,
        isContainer         = false,
        containerCount      = nil,
        containerCountText  = nil,
        charges             = nil,
        chargeTid           = nil,
        chargeText          = nil,
        transcendencePoints = nil,
        isNinjaBelt         = false,
        isFukiya            = false,
        isEquipment         = false,
    }
    if not itemObj and objectId and objectId ~= 0 and WindowData and WindowData.ObjectInfo then
        itemObj = WindowData.ObjectInfo[objectId]
    end
    if itemObj and IsNinjaBeltObjType(itemObj.objectType) then
        info.isNinjaBelt = true
    elseif itemObj and IsFukiyaObjType(itemObj.objectType) then
        info.isFukiya = true
    end
    if itemObj and itemObj.name and itemObj.name ~= L"" then
        info.itemName = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(itemObj.name)) or itemObj.name
    end
    EnsureHotbarKeywordCache()

    if props and ((props.PropertiesTids and #props.PropertiesTids > 0) or (props.PropertiesList and #props.PropertiesList > 0)) then
        -- [BUG-404] Guard against partial OPL arrival race on Scroll of Transcendence (PropertiesTids arrived before PropertiesList)
        local objTypeNum = tonumber(itemObj and itemObj.objectType) or 0
        local itemNameUtf8 = (info.itemName and ToUTF8String(info.itemName)) or ""
        if (objTypeNum == 5359 or IsTranscendenceScrollName(itemNameUtf8))
            and (not props.PropertiesList or #props.PropertiesList == 0)
        then
            return info
        end
        info.ready = true
        if props.PropertiesList and props.PropertiesList[1] and props.PropertiesList[1] ~= L"" then
            info.itemName = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(props.PropertiesList[1])) or props.PropertiesList[1]
        end
        -- BUG-398 / BUG-408: Detect Leather Ninja Belt (1030128/1030203) & Fukiya (1030154/1030229) via OPL TID as well
        if (not info.isNinjaBelt and not info.isFukiya) and props.PropertiesTids then
            for j = 1, #props.PropertiesTids do
                local tid = tonumber(props.PropertiesTids[j]) or 0
                if tid == 1030128 or tid == 1030203 or (ItemPropertiesInfo and ItemPropertiesInfo.NinjaBeltTid and ItemPropertiesInfo.NinjaBeltTid[tid]) then
                    info.isNinjaBelt = true
                    break
                elseif tid == 1030154 or tid == 1030229 then
                    info.isFukiya = true
                    break
                end
            end
        end
        local isThrowTube = info.isNinjaBelt or info.isFukiya

        -- [BUG-562] Resolve Quiver ammo / First Aid Belt bandage count (or weight estimate) / Regular container count
        -- BEFORE per-TID scanning so container Contents (1/1) never short-circuits Quiver Ammo (232/500).
        local spCnt, spText, spKind = ItemProperties.ResolveSpecialContainerCount(objectId, props, itemObj)
        if spKind ~= nil then
            info.isContainer = true
            if spCnt ~= nil then
                info.containerCount     = spCnt
                info.containerCountText = spText
                return info
            end
        end

        -- 2A. Scan PropertiesTidsParams directly using '@<tid>' markers
        local rawParams = props.PropertiesTidsParams
        if rawParams then
            for i = 1, #rawParams do
                local p = rawParams[i]
                local pStr = ToUTF8String(p)
                if string.sub(pStr, 1, 1) == "@" then
                    local tidNum = tonumber(string.sub(pStr, 2))
                    if tidNum then
                        if ItemPropertiesInfo and ItemPropertiesInfo.ChargesTid and ItemPropertiesInfo.ChargesTid[tidNum] then
                            local tok = ItemPropertiesInfo.ChargesTid[tidNum]
                            local raw = string.gsub(ToUTF8String(rawParams[i + tok] or ""), ",", "")
                            local q = tonumber(raw)
                            -- BUG-398 / BUG-408: For Ninja Belts & Fukiya with poison charges (1062415) + uses remaining (1060584), always prefer 1060584
                            local shouldTake = (q ~= nil) and (info.charges == nil or (isThrowTube and tidNum == 1060584 and info.chargeTid ~= 1060584))
                            if shouldTake then
                                info.charges   = q
                                info.chargeTid = tidNum
                                if GetStringFromTid and ReplaceTokens and WindowUtils and WindowUtils.AddCommasToNumber then
                                    local tidStr = GetStringFromTid(tidNum)
                                    local tok2 = rawParams[i + 2] and ToUTF8String(rawParams[i + 2]) or ""
                                    info.chargeText = ReplaceTokens(tidStr, { WindowUtils.AddCommasToNumber(raw), WindowUtils.AddCommasToNumber(tok2) })
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 2B. Also check BuildParamsArray if charges were not yet found (or Ninja Belt / Fukiya still prefers 1060584)
        if (info.charges == nil or (isThrowTube and info.chargeTid ~= 1060584)) and ItemPropertiesInfo then
            local pMap = ItemProperties.BuildParamsArray(props)
            if pMap and props.PropertiesTids then
                for j = 1, #props.PropertiesTids do
                    local tid = tonumber(props.PropertiesTids[j]) or 0
                    local cTok = ItemPropertiesInfo.ChargesTid and ItemPropertiesInfo.ChargesTid[tid]
                    if cTok and pMap[tid] and pMap[tid][cTok] then
                        local raw = string.gsub(ToUTF8String(pMap[tid][cTok]), ",", "")
                        local q = tonumber(raw)
                        local shouldTake = (q ~= nil) and (info.charges == nil or (isThrowTube and tid == 1060584 and info.chargeTid ~= 1060584))
                        if shouldTake then
                            info.charges   = q
                            info.chargeTid = tid
                            if not isThrowTube or tid == 1060584 then
                                break
                            end
                        end
                    end
                end
            end
        end

        -- 2C. Fallback scan on PropertiesList localized lines for charges/uses, SoT points (BUG-396) & equipment markers
        local hasEquipText = false
        local titleUtf8 = (info.itemName and ToUTF8String(info.itemName)) or ""
        local isSotTitle = IsTranscendenceScrollName(titleUtf8)
        if props.PropertiesList then
            for i = 2, #props.PropertiesList do
                local lineW = props.PropertiesList[i]
                if lineW and (type(lineW) == "wstring" or type(lineW) == "userdata") and wstring and wstring.find then
                    -- [BUG-404] Skip player-vendor price / custom description lines so owner text cannot spoof charges or SoT points
                    local lineTid = (props.PropertiesTids and tonumber(props.PropertiesTids[i])) or 0
                    local isVendorPriceLine = (VENDOR_PRICE_LINE_TIDS[lineTid] == true)
                    local cleanLineW = nil
                    local lineUtf8 = nil
                    local lineLow  = nil
                    if not isVendorPriceLine then
                        cleanLineW = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(lineW)) or lineW
                        lineUtf8 = string.gsub(ToUTF8String(cleanLineW), "^%s+", "")
                        lineLow  = string.lower(lineUtf8)
                        if string.sub(lineUtf8, 1, 7) == "価格:"
                            or string.sub(lineUtf8, 1, 9) == "価格："
                            or string.sub(lineUtf8, 1, 7) == "値段:"
                            or string.sub(lineUtf8, 1, 9) == "値段："
                            or string.sub(lineUtf8, 1, 9) == "非売品"
                            or string.sub(lineLow, 1, 6) == "price:"
                            or string.sub(lineLow, 1, 12) == "not for sale"
                            or string.sub(lineLow, 1, 8) == "for sale"
                        then
                            isVendorPriceLine = true
                        end
                    end

                    local lowW = wstring.lower(lineW)
                    local isChargeLine = false
                    if not isVendorPriceLine then
                        if (wstring.find(lineW, _CHG_JP_CHARGE_W) and not wstring.find(lineW, _CHG_JP_CHGTIME_W))
                            or wstring.find(lineW, _CHG_JP_OTHER_W[1])
                            or wstring.find(lineW, _CHG_JP_OTHER_W[2])
                            or wstring.find(lineW, _CHG_JP_OTHER_W[3])
                            or (wstring.find(lowW, L"charges") and not wstring.find(lowW, L"charge time"))
                            or wstring.find(lowW, L"uses remaining")
                            or wstring.find(lowW, L"petals:")
                        then
                            isChargeLine = true
                        end
                    end
                    if isChargeLine then
                        cleanLineW = cleanLineW or ((WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(lineW)) or lineW)
                        if not info.chargeText or info.chargeText == L"" then
                            info.chargeText = cleanLineW
                        end
                        if info.charges == nil then
                            local cleanStr = string.gsub(ToUTF8String(cleanLineW), ",", "")
                            local numStr = string.match(cleanStr, "(%d+)")
                            if numStr and tonumber(numStr) ~= nil then
                                info.charges = tonumber(numStr)
                            end
                        end
                    end

                    -- BUG-396 / BUG-404: Two-stage AND extraction for Scroll of Transcendence skill points (0.1 - 5.0)
                    if not isVendorPriceLine and isSotTitle and info.transcendencePoints == nil then
                        cleanLineW = cleanLineW or ((WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(lineW)) or lineW)
                        lineUtf8 = lineUtf8 or ToUTF8String(cleanLineW)
                        lineLow  = lineLow  or string.lower(lineUtf8)
                        if (string.find(lineUtf8, "スキル", 1, true) and string.find(lineUtf8, "ポイント", 1, true))
                            or (string.find(lineLow, "skill:", 1, true) and string.find(lineLow, "point", 1, true))
                        then
                            local ptStr = string.match(lineUtf8, "(%d+%.%d+)")
                                or string.match(lineUtf8, "([1-5])%s*ポイント")
                                or string.match(lineLow, "([1-5])%s*point")
                            local ptVal = ptStr and tonumber(ptStr) or nil
                            if ptVal and ptVal >= 0.09 and ptVal <= 5.01 then
                                local rounded = math.floor(ptVal * 10 + 0.5) / 10
                                if rounded >= 0.1 and rounded <= 5.0 then
                                    info.transcendencePoints = rounded
                                end
                            end
                        end
                    end

                    if not isVendorPriceLine and not hasEquipText then
                        for k = 1, #_EQUIP_LINE_JP_W do
                            if wstring.find(lineW, _EQUIP_LINE_JP_W[k]) then
                                hasEquipText = true
                                break
                            end
                        end
                        if not hasEquipText then
                            for k = 1, #_EQUIP_LINE_EN_W do
                                if wstring.find(lowW, _EQUIP_LINE_EN_W[k]) then
                                    hasEquipText = true
                                    break
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 2D. Determine if item is Equipment (Weapon / Armor / Clothing / Shield / Accessory / Spellbook)
        -- BUG-387: Charged items require true equipment TID/text (never misclassify crafting hammers/tools by name heuristic)
        if not ItemProperties.IsKnownConsumableOrStackable(itemObj) then
            local hasTrueEquipTid = false
            if props.PropertiesTids then
                for j = 1, #props.PropertiesTids do
                    local tid = tonumber(props.PropertiesTids[j]) or 0
                    if ItemProperties.EquipmentTids[tid]
                        or (tid >= 1060400 and tid <= 1060455)
                        or (tid >= 1061166 and tid <= 1061179)
                    then
                        hasTrueEquipTid = true
                        break
                    end
                end
            end
            if hasEquipText or hasTrueEquipTid then
                info.isEquipment = true
            elseif info.charges == nil then
                info.isEquipment = ItemProperties.IsEquipmentByNameOrType(itemObj, info.itemName)
            end
        end
        -- BUG-398 / BUG-408: Empty Ninja Belt & Fukiya omit 1060584 -> normalize to 0 charges; insured ones are still charged throwables, never generic equipment
        if isThrowTube then
            info.isEquipment = false
            if info.charges == nil then
                info.charges   = 0
                info.chargeTid = 1060584
            end
        end
    else
        -- Properties not yet populated by C++; infer equipment from name/type so weapons/armor never flash a false count
        info.ready       = false
        info.isEquipment = (not info.isNinjaBelt and not info.isFukiya) and ItemProperties.IsEquipmentByNameOrType(itemObj, nil) or false
    end

    return info
end

-- Non-registering O(1) cache/live peek for ContainerManager charge display (zero OPL packet emission)
function ItemProperties.TryPeekHotbarItemDisplayInfo(objectId, itemObj)
    if not objectId or objectId == 0 then
        return nil
    end
    local dCache = ItemProperties._HotbarDisplayInfoCache and ItemProperties._HotbarDisplayInfoCache[objectId]
    if dCache and dCache.info and dCache.info.ready then
        return dCache.info
    end
    local props = nil
    if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objectId] then
        local live = WindowData.ItemProperties[objectId]
        if (live.PropertiesTids and #live.PropertiesTids > 0) or (live.PropertiesList and #live.PropertiesList > 0) then
            props = live
        end
    end
    if not props and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[objectId] then
        local cached = ItemProperties.CachedObjectProps[objectId]
        local cData  = (type(cached) == "table" and cached.data) or cached
        if cData and ((cData.PropertiesTids and #cData.PropertiesTids > 0) or (cData.PropertiesList and #cData.PropertiesList > 0)) then
            props = cData
        end
    end
    if not props then
        return nil
    end
    local info = ItemProperties.ParseHotbarDisplayInfoFromProps(objectId, props, itemObj)
    ItemProperties._HotbarDisplayInfoCache[objectId] = {
        propsRef = props,
        info     = info,
    }
    return info
end

function ItemProperties.GetHotbarItemDisplayInfo(objectId, itemObj)
    if not objectId or objectId == 0 then
        return { ready = false, isContainer = false, transcendencePoints = nil, isEquipment = false }
    end

    -- 1. If the item is a currently open Sub-Container, WindowData.ContainerWindow[objectId].numItems is live
    if ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[objectId]
        and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[objectId]
        and WindowData.ContainerWindow[objectId].numItems ~= nil then
        return {
            ready               = true,
            itemName            = nil,
            isContainer         = true,
            containerCount      = tonumber(WindowData.ContainerWindow[objectId].numItems),
            charges             = nil,
            chargeTid           = nil,
            chargeText          = nil,
            transcendencePoints = nil,
            isEquipment         = false,
        }
    end

    -- 2. Inspect WindowData.ItemProperties[objectId] via unified snapshot cache (never unregisters prematurely)
    local props = ItemProperties.GetObjectPropertiesArray(objectId, "ItemProperties.GetHotbarItemDisplayInfo")
    local dCache = ItemProperties._HotbarDisplayInfoCache[objectId]
    if props and dCache and dCache.propsRef == props then
        return dCache.info
    end

    local info = ItemProperties.ParseHotbarDisplayInfoFromProps(objectId, props, itemObj)
    if props and info.ready then
        ItemProperties._HotbarDisplayInfoCache[objectId] = {
            propsRef = props,
            info     = info,
        }
    end

    return info
end

function ItemProperties.GetCharges(objectId)
    if not objectId or objectId == 0 then
        return nil
    end
    local info = ItemProperties.GetHotbarItemDisplayInfo(objectId)
    if info.isContainer and info.containerCount ~= nil then
        return { towstring(info.containerCount), info.containerCount }
    elseif info.charges ~= nil then
        return { info.chargeText or towstring(info.charges), info.charges }
    end
    return nil
end

function ItemProperties.OnPlayerBackpackMouseover()
    local backpackId = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK] and WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK].objectId or 0
    if backpackId ~= 0 then
        ItemProperties.SetActiveItem({
            windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name or "Root",
            itemId     = backpackId,
            itemType   = WindowData.ItemProperties.TYPE_ITEM,
        })
    end
end

----------------------------------------------------------------
-- Tooltips Compatibility Bridge (Routes text-only tooltips through
-- ItemProperties so all UI & Hotbar tooltips share the 0.78x font scale)
----------------------------------------------------------------
Tooltips = Tooltips or {}
Tooltips.ANCHOR_WINDOW_TOP    = 1
Tooltips.ANCHOR_WINDOW_BOTTOM = 2
Tooltips.ANCHOR_WINDOW_LEFT   = 3
Tooltips.ANCHOR_WINDOW_RIGHT  = 4
Tooltips.ANCHOR_CURSOR        = 5

Tooltips._Pending = nil

function Tooltips.CreateTextOnlyTooltip(windowName, text)
    local targetWin = windowName or (SystemData.ActiveWindow and SystemData.ActiveWindow.name) or "Root"
    if not text or text == L"" or text == "" then
        -- BUG-005: Start multi-line buffer for legacy SetTooltipText / SetTooltipColor / Finalize callers
        Tooltips._Pending = {
            windowName = targetWin,
            rows       = {},
            colors     = {},
            maxRow     = 0,
        }
        return
    end
    Tooltips._Pending = nil
    local wText = (type(text) == "wstring") and text or Artemis.W(tostring(text))
    ItemProperties.SetActiveItem({
        windowName = targetWin,
        itemId     = 999999,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = L"",
        body       = wText,
    })
end

function Tooltips.SetTooltipText(row, col, text)
    local p = Tooltips._Pending
    if not p then return end
    row = tonumber(row) or 1
    if row < 1 then row = 1 end
    local wText = (type(text) == "wstring") and text or Artemis.W(tostring(text or ""))
    if p.rows[row] and p.rows[row] ~= L"" and (tonumber(col) or 1) > 1 then
        p.rows[row] = p.rows[row] .. L" " .. wText
    else
        p.rows[row] = wText
    end
    if row > p.maxRow then p.maxRow = row end
end

function Tooltips.SetTooltipColor(row, col, r, g, b)
    local p = Tooltips._Pending
    if not p then return end
    row = tonumber(row) or 1
    if row < 1 then row = 1 end
    p.colors[row] = { r = tonumber(r) or 230, g = tonumber(g) or 235, b = tonumber(b) or 245 }
end

function Tooltips.Finalize()
    local p = Tooltips._Pending
    if not p or p.maxRow <= 0 then
        return
    end
    Tooltips._Pending = nil
    local lines      = {}
    local lineColors = {}
    for i = 1, p.maxRow do
        if p.rows[i] and p.rows[i] ~= L"" then
            local idx = #lines + 1
            lines[idx]      = p.rows[i]
            lineColors[idx] = p.colors[i]
        end
    end
    if #lines == 0 then return end
    ItemProperties.SetActiveItem({
        windowName = p.windowName,
        itemId     = 999998,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        detail     = ItemProperties.DETAIL_LONG,
        title      = L"",
        lines      = lines,
        lineColors = lineColors,
    })
end

function Tooltips.AnchorTooltip(anchorType)
    -- Positioned automatically near cursor by ItemProperties.UpdateItemPropertiesData
end

function Tooltips.ClearTooltip()
    Tooltips._Pending = nil
    ItemProperties.ClearMouseOverItem()
end

-- [BUG-562] Regression Self-Test: Quiver Ammo & First Aid Belt Count / Weight Estimate (6 cases)
function ItemProperties.RunQuiverBeltCountSelfTest()
    local failures = {}
    local function check(cond, msg)
        if not cond then
            failures[#failures + 1] = msg
        end
    end
    local function wr(s)
        if Artemis and Artemis.W_Raw then return Artemis.W_Raw(s) end
        return towstring(s or "")
    end

    -- Case 1: JP Quiver OPL ("矢弾: 232/500 (矢)" + "矢弾コスト: -30%" + "内容: 1/1, 重量: 24/50") -> 232 (never 1)
    local pQuivJp = {
        PropertiesTids = { 1075265, 1075208, 1072241 },
        PropertiesTidsParams = { "@1072241", "1", "1", "24", "50" },
        PropertiesList = {
            L"Serpent Skin Quiver",
            wr("矢弾: 232/500 (矢)"), -- loc-skip:opl-match
            wr("矢弾コスト: -30%"), -- loc-skip:opl-match
            wr("内容: 1/1, 重量: 24/50"), -- loc-skip:opl-match
        },
    }
    local c1, t1, k1 = ItemProperties.ResolveSpecialContainerCount(910001, pQuivJp, { objectType = 11011, name = L"Serpent Skin Quiver" })
    check(c1 == 232 and t1 == nil and k1 == "quiver", "Case1 JP Quiver -> 232")
    local h1 = ItemProperties.ParseHotbarDisplayInfoFromProps(910001, pQuivJp, { objectType = 11011, name = L"Serpent Skin Quiver" })
    check(h1 and h1.isContainer and h1.containerCount == 232, "Case1 Hotbar JP Quiver -> 232")

    -- Case 2: EN Quiver OPL ("Ammo: 150/500 (Bolt)" + "Lower Ammo Cost 30%" + "Contents: 1/1 items, 15/50 stones") -> 150
    local pQuivEn = {
        PropertiesTids = { 1075265, 1075208, 1072241 },
        PropertiesTidsParams = { "@1072241", "1", "1", "15", "50" },
        PropertiesList = {
            L"Elven Quiver",
            L"Ammo: 150/500 (Bolt)",
            L"Lower Ammo Cost 30%",
            L"Contents: 1/1 items, 15/50 stones",
        },
    }
    local c2, t2 = ItemProperties.ResolveSpecialContainerCount(910002, pQuivEn, { objectType = 11010, name = L"Elven Quiver" })
    check(c2 == 150 and t2 == nil, "Case2 EN Quiver -> 150")

    -- Case 3: Empty Quiver OPL (no Ammo line + Contents 0/1) -> 0
    local pQuivEmpty = {
        PropertiesTids = { 1075208, 1072241 },
        PropertiesTidsParams = { "@1072241", "0", "1", "0", "50" },
        PropertiesList = {
            L"Serpent Skin Quiver",
            wr("矢弾コスト: -30%"), -- loc-skip:opl-match
            wr("内容: 0/1, 重量: 0/50"), -- loc-skip:opl-match
        },
    }
    local c3, t3 = ItemProperties.ResolveSpecialContainerCount(910003, pQuivEmpty, { objectType = 11011, name = L"Serpent Skin Quiver" })
    check(c3 == 0 and t3 == nil, "Case3 Empty Quiver -> 0")

    -- Case 4: Multiple quivers independent (A=232, B=500, C=0)
    local pQuivB = {
        PropertiesTids = { 1075265, 1072241 },
        PropertiesList = { L"Quiver B", L"Ammo: 500/500 (Arrow)", L"Contents: 1/1 items, 50/50 stones" },
    }
    local c4a = ItemProperties.ResolveSpecialContainerCount(910011, pQuivJp, { objectType = 11011 })
    local c4b = ItemProperties.ResolveSpecialContainerCount(910012, pQuivB, { objectType = 11011 })
    local c4c = ItemProperties.ResolveSpecialContainerCount(910013, pQuivEmpty, { objectType = 11011 })
    check(c4a == 232 and c4b == 500 and c4c == 0, "Case4 Multi-quiver independent")

    -- Case 5: First Aid Belt (unloaded with contents -> ~320, unloaded empty -> 0, loaded snapshot -> exact 318)
    local beltNameW = wr("応急処置ベルト") -- loc-skip:opl-match
    local pBeltFull = {
        PropertiesTids = { 1072241 },
        PropertiesTidsParams = { "@1072241", "1", "1", "32", "100" },
        PropertiesList = {
            beltNameW,
            wr("10%包帯による回復ボーナス"), -- loc-skip:opl-match
            wr("内容: 1/1, 重量: 32/100"), -- loc-skip:opl-match
            wr("重量軽減: 50%"), -- loc-skip:opl-match
        },
    }
    local c5a, t5a = ItemProperties.ResolveSpecialContainerCount(910021, pBeltFull, { name = beltNameW })
    check(c5a == 320 and t5a == "~320", "Case5a Unloaded First Aid Belt -> 320, ~320")

    local pBeltEmpty = {
        PropertiesTids = { 1072241 },
        PropertiesTidsParams = { "@1072241", "0", "1", "0", "100" },
        PropertiesList = {
            beltNameW,
            wr("10%包帯による回復ボーナス"), -- loc-skip:opl-match
            wr("内容: 0/1, 重量: 0/100"), -- loc-skip:opl-match
        },
    }
    local c5b, t5b = ItemProperties.ResolveSpecialContainerCount(910022, pBeltEmpty, { name = beltNameW })
    check(c5b == 0 and t5b == nil, "Case5b Empty First Aid Belt -> 0, nil")

    -- Loaded snapshot exact count (318 bandages)
    local savedSnap = ContainerWindow and ContainerWindow.KnownPlayerSubBagItems and ContainerWindow.KnownPlayerSubBagItems[910023]
    local savedMeta = ContainerWindow and ContainerWindow.KnownSubBagItemMeta and ContainerWindow.KnownSubBagItemMeta[910099]
    if ContainerWindow then
        ContainerWindow.KnownPlayerSubBagItems = ContainerWindow.KnownPlayerSubBagItems or {}
        ContainerWindow.KnownSubBagItemMeta    = ContainerWindow.KnownSubBagItemMeta    or {}
        ContainerWindow.KnownPlayerSubBagItems[910023] = { 910099 }
        ContainerWindow.KnownSubBagItemMeta[910099]    = { objectType = 3617, hueId = 0, quantity = 318 }
        local c5c, t5c = ItemProperties.ResolveSpecialContainerCount(910023, pBeltFull, { name = beltNameW })
        check(c5c == 318 and t5c == nil, "Case5c Loaded First Aid Belt -> exact 318")
        ContainerWindow.KnownPlayerSubBagItems[910023] = savedSnap
        ContainerWindow.KnownSubBagItemMeta[910099]    = savedMeta
    end

    -- Case 6: Regular container (Pouch: Contents 14/125, Weight 42/400) -> 14
    local pPouch = {
        PropertiesTids = { 1072241 },
        PropertiesTidsParams = { "@1072241", "14", "125", "42", "400" },
        PropertiesList = { L"Pouch", wr("内容: 14/125, 重量: 42/400") }, -- loc-skip:opl-match
    }
    local c6, t6, k6 = ItemProperties.ResolveSpecialContainerCount(910030, pPouch, { objectType = 3705, name = L"Pouch" })
    check(c6 == 14 and t6 == nil and k6 == "container", "Case6 Regular container -> 14")

    return (#failures == 0), failures
end

-- [BUG-631] Regression Self-Test: Dedicated EQPOS_BANK listener isolation (no "Root" collision),
-- weapon-swap icon & ActiveWeaponAbilityId sync, and stale-cache self-repair on ActivateAbility
function EquipmentData.RunWeaponAbilitySwapSelfTest()
    local failures = {}
    local function check(cond, msg)
        if not cond then
            failures[#failures + 1] = msg
        end
    end

    local origGetWpn   = GetWeaponAbilityId
    local origUpdIcon  = EquipmentData.UpdateAbilityIcon
    local origTint     = WindowSetTintColor
    local origDoesWin  = DoesWindowNameExist
    local origRegEv    = WindowRegisterEventHandler
    local origUnregEv  = WindowUnregisterEventHandler
    local origRegIcons = EquipmentData.RegisteredAbilityIcons
    local origCurAb    = { EquipmentData.CurrentWeaponAbilities[1], EquipmentData.CurrentWeaponAbilities[2] }
    local origInstId   = WindowData and WindowData.UpdateInstanceId
    local origActiveId = GameData and GameData.Abilities and GameData.Abilities.ActiveAbility
    local origActiveTy = GameData and GameData.Abilities and GameData.Abilities.ActiveAbilityType
    local origHotbarAb = HotbarSystem and HotbarSystem.ActiveWeaponAbilityId

    local liveAbilities = { [1] = 29, [2] = 22 } -- Bokuto: Feint / Nerve Strike
    local iconUpdates = {}
    local tintUpdates = {}
    local boundEvents = {}

    local ok631, err631 = pcall(function()
        GetWeaponAbilityId = function(slot) return liveAbilities[slot] or 0 end
        EquipmentData.UpdateAbilityIcon = function(win, moveId) iconUpdates[win] = moveId end
        WindowSetTintColor = function(win, r, g, b) tintUpdates[win] = { r = r, g = g, b = b } end
        DoesWindowNameExist = function(win)
            if win == "MockSpmSlot1SquareIcon" or win == "MockSpmSlot2SquareIcon" then return true end
            return origDoesWin and origDoesWin(win) or false
        end
        WindowRegisterEventHandler = function(win, ev, fn)
            boundEvents[tostring(win) .. "::" .. tostring(ev)] = fn
        end
        WindowUnregisterEventHandler = function(win, ev)
            boundEvents[tostring(win) .. "::" .. tostring(ev)] = nil
        end

        EquipmentData.RegisteredAbilityIcons = {
            ["MockSpmSlot1"] = EquipmentData.WEAPONABILITY_PRIMARY,
            ["MockSpmSlot2"] = EquipmentData.WEAPONABILITY_SECONDARY,
        }

        -- Case 1: RebindRootWeaponAbilityEvents binds all 3 weapon-ability handlers on "Root"
        EquipmentData.RebindRootWeaponAbilityEvents()
        if WindowData and WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot.Event then
            check(boundEvents["Root::" .. tostring(WindowData.PlayerEquipmentSlot.Event)] == "EquipmentData.UpdateWeaponAbilities",
                "BUG631 Case1a: Root PlayerEquipmentSlot.Event bound to EquipmentData.UpdateWeaponAbilities")
        end
        if SystemData and SystemData.Events and SystemData.Events.ABILITY_DISPLAY_ACTIVE then
            check(boundEvents["Root::" .. tostring(SystemData.Events.ABILITY_DISPLAY_ACTIVE)] == "EquipmentData.ActivateAbility",
                "BUG631 Case1b: Root ABILITY_DISPLAY_ACTIVE bound to EquipmentData.ActivateAbility")
        end

        -- Case 2: Swap weapon (Bokuto 29/22 -> Katana 5/1) on EQPOS_RIGHTHAND (1) updates icons & ActivateAbility tints slot 1 red
        EquipmentData.UpdateWeaponAbilities(true)
        check(EquipmentData.CurrentWeaponAbilities[1] == 29 and EquipmentData.CurrentWeaponAbilities[2] == 22, "BUG631 Case2a: Initial Bokuto 29/22")

        liveAbilities[1] = 5 -- Double Strike
        liveAbilities[2] = 1 -- Armor Ignore
        if WindowData then WindowData.UpdateInstanceId = EquipmentData.EQPOS_RIGHTHAND end
        EquipmentData.UpdateWeaponAbilities()
        check(EquipmentData.CurrentWeaponAbilities[1] == 5 and EquipmentData.CurrentWeaponAbilities[2] == 1, "BUG631 Case2b: Swapped Katana 5/1")
        check(iconUpdates["MockSpmSlot1"] == 5 and iconUpdates["MockSpmSlot2"] == 1, "BUG631 Case2c: Hotbar icons refreshed to 5/1")

        if GameData and GameData.Abilities and SystemData and SystemData.UserAction then
            GameData.Abilities.ActiveAbility     = 5
            GameData.Abilities.ActiveAbilityType = SystemData.UserAction.TYPE_WEAPON_ABILITY
            EquipmentData.ActivateAbility()
            check(tintUpdates["MockSpmSlot1SquareIcon"] and tintUpdates["MockSpmSlot1SquareIcon"].r == 255 and tintUpdates["MockSpmSlot1SquareIcon"].g == 0,
                "BUG631 Case2d: Activated Double Strike tints primary icon red")
        end

        -- Case 3: Stale cache self-repair on ActivateAbility (cache stuck at 29/22 while live is 5/1)
        EquipmentData.CurrentWeaponAbilities[1] = 29
        EquipmentData.CurrentWeaponAbilities[2] = 22
        tintUpdates = {}
        if GameData and GameData.Abilities and SystemData and SystemData.UserAction then
            GameData.Abilities.ActiveAbility     = 5
            GameData.Abilities.ActiveAbilityType = SystemData.UserAction.TYPE_WEAPON_ABILITY
            EquipmentData.ActivateAbility()
            check(EquipmentData.CurrentWeaponAbilities[1] == 5 and EquipmentData.CurrentWeaponAbilities[2] == 1,
                "BUG631 Case3a: ActivateAbility self-healed stale cache to 5/1")
            check(tintUpdates["MockSpmSlot1SquareIcon"] and tintUpdates["MockSpmSlot1SquareIcon"].r == 255 and tintUpdates["MockSpmSlot1SquareIcon"].g == 0,
                "BUG631 Case3b: Self-healed ActivateAbility tinted primary icon red")
        end

        -- Case 4: Left-hand two-handed weapon swap (EQPOS_LEFTHAND = 2) also updates icons
        liveAbilities[1] = 13 -- Whirlwind Attack
        liveAbilities[2] = 2  -- Bleed Attack
        if WindowData then WindowData.UpdateInstanceId = EquipmentData.EQPOS_LEFTHAND end
        EquipmentData.UpdateWeaponAbilities()
        check(EquipmentData.CurrentWeaponAbilities[1] == 13 and EquipmentData.CurrentWeaponAbilities[2] == 2,
            "BUG631 Case4: Two-handed EQPOS_LEFTHAND swap updated to 13/2")
    end)

    GetWeaponAbilityId                 = origGetWpn
    EquipmentData.UpdateAbilityIcon    = origUpdIcon
    WindowSetTintColor                 = origTint
    DoesWindowNameExist                = origDoesWin
    WindowRegisterEventHandler         = origRegEv
    WindowUnregisterEventHandler       = origUnregEv
    EquipmentData.RegisteredAbilityIcons = origRegIcons
    EquipmentData.CurrentWeaponAbilities[1] = origCurAb[1]
    EquipmentData.CurrentWeaponAbilities[2] = origCurAb[2]
    if WindowData then WindowData.UpdateInstanceId = origInstId end
    if GameData and GameData.Abilities then
        GameData.Abilities.ActiveAbility     = origActiveId
        GameData.Abilities.ActiveAbilityType = origActiveTy
    end
    if HotbarSystem then HotbarSystem.ActiveWeaponAbilityId = origHotbarAb end

    if not ok631 then
        failures[#failures + 1] = "BUG631 runtime error: " .. tostring(err631)
    end
    return (#failures == 0), failures
end
