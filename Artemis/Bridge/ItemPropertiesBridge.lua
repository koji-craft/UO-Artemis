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

function EquipmentData.Initialize()
    if WindowData and WindowData.PlayerEquipmentSlot then
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_RIGHTHAND)
        RegisterWindowData(WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_LEFTHAND)
        WindowRegisterEventHandler("Root", WindowData.PlayerEquipmentSlot.Event, "EquipmentData.UpdateWeaponAbilities")
    end
    if SystemData and SystemData.Events then
        WindowRegisterEventHandler("Root", SystemData.Events.ABILITY_DISPLAY_ACTIVE, "EquipmentData.ActivateAbility")
        WindowRegisterEventHandler("Root", SystemData.Events.ABILITY_RESET, "EquipmentData.ResetAbility")
    end
    EquipmentData.UpdateWeaponAbilities(true)
end

function EquipmentData.Shutdown()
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
    if initialize == true
        or (WindowData and (WindowData.UpdateInstanceId == EquipmentData.EQPOS_RIGHTHAND or WindowData.UpdateInstanceId == EquipmentData.EQPOS_LEFTHAND)) then
        EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY]   = GetWeaponAbilityId(EquipmentData.WEAPONABILITY_PRIMARY)
        EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] = GetWeaponAbilityId(EquipmentData.WEAPONABILITY_SECONDARY)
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
    local abilityId = GameData.Abilities.ActiveAbility
    local type = GameData.Abilities.ActiveAbilityType
    if type == SystemData.UserAction.TYPE_WEAPON_ABILITY then
        local abilityIndex = 0
        if abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_PRIMARY] then
            abilityIndex = EquipmentData.WEAPONABILITY_PRIMARY
        elseif abilityId == EquipmentData.CurrentWeaponAbilities[EquipmentData.WEAPONABILITY_SECONDARY] then
            abilityIndex = EquipmentData.WEAPONABILITY_SECONDARY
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
        return EquipmentData.CurrentWeaponAbilities[index] or 1
    end
    return 1
end

EquipmentData.TileArtCache = {}
EquipmentData.LegacyBBoxCache = {}
EquipmentData.LegacyBBoxData = string.gsub([[
!!MM5"9l7"5g$"4g!"9l!!!!!!!!!!!!2",~!!!!!!!!!!!!!!!!!!!!!!!!!"Mg4":h!"9e4"&O!"MP5"9P!"9M4"&:!"9K5"9L!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"Ma!">b1"=a1".N!!!!!!!!!!!!/"?b!"?c!"MH2"<G!"=H2"-8!"?J/"?J!!!!!!!!!!!!4")|!!!!!!!!!!!!!!!!!!!!!!!!!"Mg!"<g3";f3"*R
!"MP!"<P3";O3"*>!!!!!!!!!"CU!!!!5"=Y!!!!!!!!!!!!!!!!!"<C3";A!"<B3";B!"MC!"<B3";B!!<H2"<G!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"@p."@n
!"Mp."3b!"@Z."@X!"MZ."3L;"3L!"3L!"@Q."@O!"MQ."3C!!!!!!!!!"@^!!!!."@Z!!!!!!!!!!!!!"Mu!"Mu!"M|!"@M."@L!!Md!!Me!!MU!!MU!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!Me!!Mf!!MU!!MU!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mh,"Bk!"Ak,"6a-"@j""@k,"Bh
!"Ak""@W-"AU!!@X-"AW!!!!!!!!!!!!5"%x!!!!!!!!!!!!!!!!!!!!!!!!!!!!5"%x!!!!!!!!!!!!!!!!!"Mb!"Bc!"Mc!!!!!!!!!!!!!!!!!"MO5"9O!"9N5"%:
!"9D4":E#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-"AY!"AY!!!!!!!!!!!!!"7G7"7G!!!!!!!!-"AO!"AO-"5g!"MO-"AM!"AM-"5@!";H
+"79-"793";H!!!!!!!!!"@J."@J!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!3"){!!!!!!!!!!!!!!!!!!!!
3"){!!!!!!!!!!!!!!!!!!!!3"){!!!!!!!!!"Mg!";g3";g3")R!"MJ!";J3";J3")8!!!!!!!!!">U!!!!0">W!"MJ!";J3";J3")8!!!!!!!!!!!!!!!!!!!!!!!!
!!!!3";y!!!!!";y!";G3";G!!!!!!!!!!!!2"+}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"<U!!!!2"<U
!"MC!"<C2"<C2"+2!!!!!!!!!"6a8"6a!!!!!!<H2!<H!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"Ml!"Al-"Al-"5`!"Mm-"Am!"Am-"5a!!!!!!!!!!!!-!AY!!AY-!AA!!AA!!!!-"Ay!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""Ig$!Jl!!Jo
$!Jo!"Ay!"Mm-"Am!"Am$"Gg$"Fh/"P`5"EW!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!<H2!<H."@L!"?L2"+k!"M|!";>!";=!"<|3";>
3";=2"<|2"+W!!!!!!!!!!!!!!!!2"+{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"@L."@L!!<H2!<H2"+C!!!!!!!!!!!!2"+{!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!=H1!=H-"Ay4"+-:"+-4"+9:"+9!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"AY!!!!-"AY!!!!-"5f!!!!!"AO!!!!-"AO!!!!!"7G
7"7G+"77!";G-"787"7G!!!!!!!!!"ML!"AJ-"AK-"6>!"@L."@L."@L!"?L!!!!!!!!!!!!5"%s!!!!!!!!!!!!!!!!5"7o#"7o#$HA#$HA#$HA#$HA#$HA!!!!!!!!
!!!!2"+}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!<H2!<H7!-EF"?D!!!!!"Mw!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!4"((3"A:!"BT*"DU,"BT!"DU
!!!!!!!!!!!!#$HA#$HA!!!!!!!!!!!!/"-s!!8H6!8H!!!!!!!!!!!!!!!!!!!!!!!!!!!!5"%s!!!!!!!!!!!!!!!!5"7o#"7o."-+/".-3"**3"**3"**!!224".8
!!!!!!!!!!!!!!!!!">Q0">R!">E0">E!!!!!!!!1"*-!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ok+";a,"Dw!"Dw!"Dw!";;!"M;!";7!"791"==6"8;3";9!"AX!"?L/"?K/"?F!"?F/"?V!"Dw,"Dw!"Dw,"Dw
!!!!!!!!1!02'!AI-!68,!79+!;<'!AB(!76-!9<#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!3"){!!!!!!!!!!!!!!!!!!!!3"){!!!!!!!!!!!!!!!!!!!!3"){
!"Mg!";g3";g3")R!";G3";G!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!!!!!!">U!!!!0">W!"MJ!";J3";J3")8!"MJ!";J3";J3")8!!!!3";y!!!!!";y
#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Mp!"Mp,"Bp!!B|!"Bq!"Bo,!B|,"Bo,"BZ!"BZ!"B^,"B^+"Tf&";A#$HA#$HA!!!!!!!!!!!!
5"%s!!!!!!!!!!!!!!!!5"7o#"7o!!!!!!!!!!!!!!!!!!!!#$HA#$HAh"*)^",0e"*),"*)4",0/"*)#$HA#$HA#$HA#$HA!"Mk!">k0">k0"/X!"MS!">T0">S0"/C
,!8:)!?>*!:9*!99+!9A&!?>0!14-!53,!5<*!9=*!9:%!CB)!;8+!8>#$HA*!;<%!B7#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!,"BZ!"BZ#$HA#$HA!!!!!!!!!!!!5"%s!!!!!!!!!!!!!!!!5"7o#"7oh"*)^",0e"*),"*)4",0/"*)d!9A!!9A#"389"38!"7=7"7=#$HA!!!!!!!!
!!!!2"+}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"<U!!!!2"<U!"MC!"<C2"<C2"+2!!!!
#$HA#$HA#$HA#$HA*!;F&"::&"::/"::/"::("?F("?H("?H!"MF!!!!!!!!!!!!#$HA#$HA!"Mf!"9f4":e4"&L@"AI""LI-"AH!"?G-"9B-"79!":G!"Mg!"MP!">f
0">f0"/Q!">S0">P!">e0">a!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mw!">w0">w0"/g!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md
!"Md!"Md'!;:(!=<.!44-!89#!B2!!G:-!68*!<3!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM)"9t!"<t
!!!!!!!!!"8Q6"8T!"MQ6"4Y="1j5"9t2"<t!"1j%"4Y6"4Y="1j%"4Y!"1j!!!!!!!!!!!!6"8=!"8=!!!!#$HA#$HA!!!!!!!!!">U!!!!0">W!!!!!!!!!">U!!!!
0">W!"MJ!";J3";J3")8!!!!!!!!!">U!!!!0">W!!!!!!!!!">U!!!!0">W!"MJ!";J3";J3")8#$HA#$HA#$HA#$HA#$HA&"CM&"CM&"CM&"CM!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
#$HA!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!MM!"M86!8M!!8M!!M8!!MM!!MM!!MM!!MM#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM"!LL!"LL!"LL!"LL!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM""LL""LL!!MM""LL""LL"!LL!!LL"!LL!!LL!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!"ML!!MM!!MM!!MM!"ML
!!MM!!MM!!MM!"ML!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%!EA
%!II!!MI%!IM!!II!!IM!!MI/"?E!"?E%"E=%"II!"MI%!IM!"II!!IM!"MI="1>%!E70">E!"6E!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%"E6!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!QR!!QT!"QF!!Qc!"QS!"QS!"QS!"PT!"PR!!Qc!!QT!!QC!!Qc!!QT!!QF!"OM!"MY!"PB!!PQ!"NP!"LB!"OZ!!OM!"PM!"PO!"NN!"ON
!"PM"!Na!"PB!!Q`!"NM!!QD!!Q`"!PO!!QD!!QP!!QQ!"OD!!Qa!"ON!"QO!"QQ!"ON!"PN!"ML!"MX!"OB!"NN!"MN!"LB!"NY!"NN!"NM!"ON!"MM!"NO""ML"!MY
"!NB!!PN!!MY!!MD!!NP!!OR!"LA!!P^!!PN!"PN!"PN!"PN!"ON!!PN""NY"!PD!"M1&"H1!"H0!!!!#$HAF"TbD"a9H"VI!!!!(!F|H"Tn!"Td)"_9!"SG!!!!!!F{
!!M7!"M77!7M!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!7M#"To#$HA#$HA!"1>!"MK!"MX!"PE!!QT!"QT%"KB!!P`!"QT#"NK!"QN!"NQ!"QO#"NK#!O^$"MB"!NC!"NA
""MW!"MX""ML"!MY!"MM!!NC""MM!!MM""NM""ML)"H@!"F=!"IR'!HR'!DO("A:!"ED+"DB""MW!"NA""MW!"NA"!NC!"NA""MW!"MX""ML"!MY!"MM!!NC""MM!!MM
""NM""ML)"H@!"F=!"IR'!HR'!DO("A:!"ED+"DB!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!"MX"!NC!"MX"!NC!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"ML$"MM$"ML'!HR$"ML$"MM$"ML$"ML$"MM$"ML="1>!"1>="1>!"1>="1A!"1A!"1>="1>="1>!"1>!"II!"II"!NC!"NA""MW
!"MX""ML"!MY!"MM!!NC""MM!!MM""NM""ML)"H@!"F=!"IR'!DO("A:!"ED+"DB""MW!"NA!"MX"!NC!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA!"MY!"NM!"NB!"ML
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!"Md!"Md!"Md
!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MY+"CS!"DS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!"Md!"MS!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS
!"MR!"Md!"Md!"Md!"MW+"CS!"CS!"MH!"MS!"MS!"Md!"MS!"MS!"MH!"MW!"Md!"Md!"Md!"MS!"MS!"MR!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md
!"MR!"Md!"Md!"Md!"MM!"MM!"Md!"Md!"MM!"ML!"Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MX+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md
!"Md+"CS!"CS!"ML!"ML!"Md!"Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!!!!!"My!!!!!"MR
!"Md!"Md!"Md!"Md!"Md!"MS!"MS!"MT!"Md!"MS!"MS!"MR!"Md!"Md!"Md!!!!!"My!!!!!"MM!"MM!"Md!"Md!!MW!"My!!!!!"Md!"Md!"Md!"MS!"MS!"MM!!C^
+"CT!"MM!"MM!!C^+"CT!"MN!"MW!"CT!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ#$HA#$HA#$HA#$HA#$HA0"7F!"?R/"?R#"J|!"Md#$HA#$HA#$HA#$HA!"MR!"Md
!"9|>!D~!!!!!!!!!!E~5"9|!"9y5"9y!"9n5"9n!"9k5"9k!"9c5"9c!"9`5"9`!"9X5"9X!"9V5"9V!"9S5"9S!"9Q5"9Q!"9R5"9R!"9P5"9P5"9|!!D~!!!!!!!!
!"9|)!E~5"9y!"9y5"9m!"9m5"9k!"9k5"9c!"9c5"9`!"9`5"9X!"9X5"9U!"9U5"9S!"9S5"9P!"9P5"9R!"9R5"9O!"9O#$HA#$HA#$HA#$HA!!MM#$HA#$HA#$HA
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Md!"Mj!":j3";i5"%S!":j5"9i!":i"";i!":i;";i!":i!";i
3";i;":j3";i!":h3";i!":i3";i%":i>">~)"S~)">~!!>~6!>~!!>~!!>~!!>~:">~!!>~!">~6!>~6!>~6!>~!!=~6!>~!!>~6!>~#">~#"IY#";Y2":Y2",T#"8V
4"8V""Kb"":b3":b3")R!";c3";c!";c"";c!";c=";c!";c"";c3";c;";c3";c!";c3";c!";c3";c!";c!"Md!"=h2"<g#$HA!"Me!"Me!"ML!"MSA">Y!"@`!">P
A">P%">@F">?$">Y0">`0">P#">P5">A*">?!";g3";g4")a#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA1"Ov5"Ki3"Ov3"Ki!!!!!!!!1"Lx4"Ip
!!!!6"Lx6"Ip!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA6"CK#"?I""CI9"?I""9g7"Aa4"9g!"Aa!"MX!"9X5"9X4"'I!":X4":X4!9X"!9X4!:X!!:X4!'K
!"9L5"9L8"<i#!<i%"<i@!<i9"AE""AE""AE8"AE'"483";9!"M9!";9!!!!!!!!1"'p!!!!!!!!!!!!!!!!8"'p!!!!!!!!8"'p!!!!!!!!1"'p!!!!!!!!!!!!!!!!
!!L|!!!!'!?b!"JU$"HU!!UQ""Ix!!!!("DO#"EO!"3L;"3L!"?R/"?R!"3L;"3L!"?R/"?R!"3L;"3L/"?R!"?R!"3L;"3L!"?R/"?R!"?P/"?P+!78+!5:(!;9+!76
-!22,!22+!7:,!AG'!=@!!DF*!88!!AE,!34+!77!"BD&!>@!!!!!!!!!!!!!!!!!"IA!"I:,"84!!MM!"MT!"MT!"MT!"MT#$HA-"5<!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!:"|~!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"#t!!!!!!!!!!!!!!!!#"#t!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA."a@."2,."2,."2,%"Dm&"Dm/"91,"911"3(/"3(6"-)6"-)4"*)2"122"12/"72!"6e
!"6d!"6a""6d)"/T!"7f!"6e)"/W8"6a7"7e7"7e7"7f*";6.":5+"35#$HA0"8:&"BD&"BD/"8:0!*+4"*,7"*,4"*,7"*,4"*,7"(-9"(22"023"074"0=7"(24"02
3"072"0=9"++*"++*",,8",,5".2+"6<1"7@,"4:$"EN/"<:1".2."30."305",0/"64/"167"(-1"1)2"1*4"-'."2//"10/"2/."11)!IM8!IM'"=;*"=;4!(-."/0
2"/0'"++<"++3"0=3"074"029"(25"-/."3/1"*,4!(-$!HF&!HF%!EH&!HH5"(*6"*+4"((/!3/("=;*"=;6!-2."30."30."30."30."30/"622"0./"723"22-"62
2"0./"72/"221"201"001"201"000"65(!8:1"**."1.1".2'!A?0!,-3!,.5".2,"31-!31/"657"++3"+++",,8",,("++<"++."/-,!08,!.8!!!!!!!!!!!!5!.8
5!.8!!!!!!!!!!!!,"1A,"->!!!!!!!!!!!!2"1A6"->!!!!!!!!!!!!4"(34"(34"(34"'F4"'F4"'F!!!!!!!!!!!!:!.;."30!!!!!!!!!!!!'!.;(">8!!!!!!!!
#$HA0".90".90".90".92",;-"6E4"(0."6s1"0@1"0<."?d*"7<)"7<("7<%"Cj#"7<""7<!"7<#"?d2"7<0"7<0"7<("Cj9"7<7"7<7"7<!"Hq0">U/"+//"+//"+/
,"+/-"+/,"+/'"Hq!">U5"+/5"+/5"+/7"+/8"+/7"+/"!Fv%!Cv"!Dt'!?t(!Fv(!Cv*!Dt*!?t#$HA"!cc!!cc("@.*";9*";9!!LW!!Jb!!LW$"Jb!!Jb!!LW$"Jb
!!LW!!LW!!Jb!!Jb!!LW!!Jd!!Jd!!LW$!Jd$!Jd!!LW4";;6";;"!;;9!;;!!N{$!Mf!"Iu!!!!!!N{!!Mf&"Iu!!!!!!Nf!"Iu!!N{!!!!!!N{!!!!!!Nf&"Iu!!!!
!!N{!!N{!!!!!!N{!!!!!!Jf!"Iu!!N{!!!!%!Jf&"Iu!!Nf!"Iu!!N{!!!!!!N{!!!!.!;;6";;"!;;9!;;#$HA,"Bz,"Bz!!Cz!!Cz,"Bz!!Cz,"Bz!!Cz+"9:+"9:
,"99)";;*":2,",97"-;#$HA#$HA#$HA!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LM!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!MM!!MM!!MM!!MM
!!MM&!B8&"B86"8B!"8B!!MM!!MM!!MM&!B8&"B86"8B!"8B*"DD!"CB!!CB+!CB!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH!!MM%!ED%"ED*"DC!"DC%"IH!"IH
!!IH%!IH%!ED%"ED*!DE!!DE%!II!!HI!!IH&!HI!!MM!!MM!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH+"CB!"CB!!CB+!CB!!MM#$HA#$HA!"MX!"MO""LO!"M^
!"M_""LZ!"MY!"MP!"MO!"M^!"M^!"M^!!MZ!!MZ!!MX!!MX'"GT!"GT!"M_+":E+"9F7"7E!"7F!"DQ+"CQ+"CO!"DO+"9:#$HA!!!!!!!!!!!!!!!!-!6H!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA&"CN&"CN*":Y+":Y+":L*":L9"Cb?"Cb%"EW%"EW!!EV%"EG%"EG!!EF%"EW#$HA%"E^!"MP!"MP!"Mg!"Mg
!"SX&"NU!"SX!"MU.!>N1"3:."=E4"16,!AX"!BX""@P-"@P#$HA>">o?">o<"?a@"?a!">j$">j!!=Y$!=Y#";Y#";Y#"9R!"9R!";^!";^"";O!";O1"0<&!AH%"A=
%!BA+!@J&"BC&!EE(!AH)"A=(!BA%!@J("BC%!EE("FW("JN)"LL(!HV'"OO(!HK(!HZ("MP("OP(!HK(!IW*"LL%!LN#!Na+"LN+"MN-!MN;"Uf0"Zm"!GX/"IN*"NN
%!HV/"OO%!HK%!HZ0"MP."OP%!HK$!IW/"LL$!LN$!Ma."LN-"MN-!MN*"Uf0"Zm!!!!#!Lv!!!!!!Lv,!7<,!7<&!CF&!CF&!CF&!CF&"CD&"CD&"CC&"CC&"BC'"BC
&"DB%"DB,!7<,!7<.!6D+!6D.!6D+!6D.!6D+!6D.!6D+!6D.!6D+!6D.!6D+!6D,!7<,!7<,!7<,!7<,!7<,!7<.!6D+!6D.!6D+!6D,!7<,!7<.!6D+!6D,!7<,!7<
.!6D+!6D,!7<,!7<,!7<,!7<.!6D+!6D,!7<,!7<.!6D+!6D,!7<,!7<.!6D+!6D.!6D+!6D-!5C-!5C-!6D,!6D/!2@.!2@/!3@-!3@.!5C,!5C-!5C-!5C/!3A-!3A
-!5C-!5C.!4B-!4B-!5C-!5C.!4B-!4B/!3@-!3@-!6D,!6D.!4C-!4C-!5C-!5C.!4B-!4B-!6D,!6D-!5C-!5C/!3@-!3@.!4B-!4B-!5C-!5C-!6D,!6D-!6D,!6D
-!5C-!5C.!4C-!4C-!5C-!5C.!4B-!4B-!5C-!5C,!7<,!7<,!7<,!7<#$HA,!MJ!!MJ*"Ds""Ds+!Cy!!Cy+"MK9"Hh:"Hh/!JJ!!JJ?">n>">nA">a<">a%!0J'"Hq
!">_!"Hq0">_-"@d#"@d3":p!!!!!"7n!":p!!!!7"7n!!!!$"M?'"JT%"M?""JT'"GR'"KU("HT&"JP*"NZ("PQ-"<;*"=:4"9B!"9B&"-H<"-H2"+G2"+G("*C="*C
2"*A3"*A,!7<,!7<-":@-":6(":@("^P(":6("^P&"<;("^P("^P("=:!!Xn!!Xn&";A'";A%"@C#"@B#"Ja""Ja#"Jk"!Jv""K^!!Kv#!Jv&"206"1/'"@=&"?A&"C?
(";2)"A5,"A5="+)."-+."-+="+))"@C("CD8!10'"101"-,,";84"-@'"DD1".-:".-8"/4/"-1:"++1",,%"GF*"9:0".B."++6",,:"0/."0/,"7m,!6M?"/*(".*
7"/+8".+""KX$"GV("?=#"IN&"bQ""IE""KW$"GV#"IQ#"IQ!"LZ%"aV!"Mf!"Mf!"Mn!"Ms("?=-"NR!!!!!!!!;"EN!!!!#"eh$"@b$"Jl%"Od&"_s!!!!-"`T'"UI
&!btG"^j*"Zb$"PT'"NY/"Nb&"RQ!!!!)"<^!!!!J"cu!!CB*!DE,!@G#!=B*!>@,!A<7!79!!7C'!::*"5<*!;<$">N""?M'"DK$"DK""Lb+"CQ!"CQ&"aQ#"JQ-"?C
!"IG#$HA#"GL!"LT!"EJ$"FJ#"JE%"Dm!"Ll!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""Em""@c!!!!5"9}!!!!?!Ny!!!!!"9|!!!!!"Nt%"G=$"FI2"44""FE'"A?!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!#"JE""M_1"0-0"0,."2/*":0*";56!UT4"09%"=4%"7<*"17&"A/4"46)":4)"??-"8>,"=20"11$"0->",+1".01!+2<"My%"ju%"Tj"!my'"kv2"My
/"ju@"Vj/!my,"kv#"EU/"1@(!@D+"87)";.*";;,"9:)";>(":@."ZM("^P!!!!!!!!&"CC'"@@!!!!!!!!!!!!!!!!!!!!("<9*";2."gL)"hU8"SJ#$HA'"e`#"dQ
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"4e!!!!!!!!!!!!!!!!!!!!!!!!!!!!E"BH!!!!!!!!#"KS!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"?1!!!!!!!!!!!!-"A}!!!!!!!!!!!!!"CA7"7_!!!!!!!!!!!!!!!!!!!!!",W?"0l!!!!!!!!!!!!!!!!!!!!E"*M
!!!!!"Na!"(*!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"L7!!!!!"+e!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!_"0Gk";O%"GO&"DD!!Nf&"Iu!!N{!!!!!!N{!!!!#$HA!!!!!!!!!!!!$"UO0"UM*";5+":00!UTV"PK6"PJ
/"2/."0-/"0,%"HR("EU#$HA#$HA!"BA)!EC!!ML!!BC:"*)1"*))"*)7"*)!!BC!"45,"95,"BB9"59*!92-"=C*">71"_W*"`W!!!!%!F|!!!!!!!!!!!!#$HA#$HA
-"7,-"7,!!!!-"75-"75-"73-"72-"7/-"7*!!CE40**-"8>+"?Y*"?Y*"=5""TSD"TS+"55."66*"551"44-"76."76-";8*"=50".0=".*0"10."100"aU(!-9:!-9
)!+,:!+,$"087"08("-9:"-;1"-;1"-;1"-91"-92"+-1"+-0"08."08#$HA#$HA#$HA%"555"55&"550"-.4"-.7"(*)"-.7"-.9"04$"15'"FF2"//-"))8")/*"30
/"302"30/"4;4"'3)"(1-",2,",2;".14"*0-"(00"(58"(10".5!!!!0".50".5!"uQ!":Q!":Q+"741"74+"741"74+"741"74+"74/"46+!CO)!CO.!=I.!=I,"EN
$"EN,"EN$"EN,"062"14,"76,"7:,"062"14,"76,"7:,"062"14,"76,"7:'"BZ$"An'"Dm&"AY#$HA#$HA""NS%"KP""MT""KP#$HA#$HA!!!!,"44,"44!!!!,"41
,"41!!!!'"??'"??*":|*":1*":1!!!!'"??'"??("FV!!^{!!^{!"FV!!!!!"Mr!"Mr!!!!("++("34/"160"/2-!;L1"436",06"-/-";B,"EN/"4:1!7@/"2<."6<
!!JC!!JC-";B#$HA%";;/";;V"PN/"PND!TT!!TT!!!!!!!!!"Mr!"Mr!!!!!!!!!!^{!!My!"FV("FV!!My!!^{#$HA#$HA#$HA#$HA2"*/)"BA/"1/)";33"9_!!!!
7"7`!"7`5"7`#"7`7"5U7"5U7"5U#"5U#$HA"";u&!0j!"7Y!!7V!!7V!"7Y1"3TG"7^6"7>3"73&"73."1L0"2J0"1L-"2J.!1S0!1S0!2S-!2S1"28,"281"2L,"2L
!!**0"0-2"0-7"+*3"+*#"1Y$"-Y#"9_#"9_(!DD#!DD$!CB(!CB!!MA'!T@*!T@(!F:!"F9$"JN)!=f)!=f)!=f4"6H%"6H5"55%"55+"=d'"=d("Aw("Aw$"JN!"JN
!"II%"II)"<k*"<k'"@o("@o3"9_%"II/"305"%$5"%,("A95"%$5"%,("A95"%)5"/1("A>-"74'"74-"74'"74-"74'"74-"74,"46)!(5-"*0C"(16",27",2*".1
1"*0="(07"(53"(1#$HA."*2."*2."*2."*2."*2."*2."*2."*2."*2;"'',"&&7"&&2"&&-"&&-"&&C"&&@"%%;"%%3"&&."%%3"%%9"%&="%$C"%%("%%."%%6"%%
:")(3"()."()'"+.>"*(9"&&3"''/"&',")(3"'':"''@"(('"((."((4"))<"''!!,*!!,+#$HA#"YU("bP""=L!!Ee#"Kn1"NMV"NM,"74-"6.#$HA."33."33'!A@
("=?!!D90"94+"947"?:'"?:5"94!"941"<8""<80":6#":6C!JF'"JF."54*"54'!,,'!,,4"(13")23")33")24"(34")14")34")37"""0!56'!564"74'"742!??
G!??S"^R("^R0"65!!!!!!!!!!!!!!!!!!!!!!!!+"65!!!!%!F|%!F|%!F|%!F|""Gt""Gt("Fu("Fu!"Fq!"Fg#$HA3"+17"+,5"&&)"<..").4"'34"4.6"(*+"2,
,"+,/"'37"*0("6)3"/-/"0/4"&&+"86+"5,2".57"+),";-,"0.)"./5"-*0"(+-",1#$HA#$HA#$HA."3W;"3W1"5W!"7X-"3V!"5W9!5W0"4W5"57."00."006"**
8"**-"4A)";8&"04:"15("FF1"-24"55-"77!!FF0";;%"G>+"FF-!;L-"9F+"9F&"CO#$HA#$HA+"441"44."3:+".17".1#$HA#$HA2"-.0"-.0"88)"88+"+34"+3
*"395"))#$HA1",3'"1*5"410"/0)"*&7"13,"103"1*1"-)e"8Le"8De"8Je"8K!"8L!"8D!"8J!"8K;"3W!!Be,!Be!"3W!!!!4":u!":u!!!!!!!!4":w!":w!!!!
B"=w4"Lr$"Lp"!Ow#$HA!!MG'"?3!"LG/!?K!!MM!!?K!!ME'!@1!!LE/".10"020"-/,"024"///"66#$HA5".25".25".24".21",34"--7"--/!--2!--1"*-4"*-
8"*-7"*-1"+,%!++2"*02"*02"*01"43."43,"Wt""Wt/!;L!!:L'",'*"(-("+,/"+*'"','",*!!!!%"Ip%"xp%"Ip!!!!!"Ip!"xp!"Ip!"Mf!!!!!"Mf-";85"))
3".*#!GB%!GB2"/7."/72"-/2",/1"./0"./5"0.5"0.0"30*"202"122"126"14+"14-",/9",/&"336"33("bP$"bP&"_R-"88&"G>*!20*!2//"2..!,-'!231"31
)"20)"20,"00*"+,*"88""G>."6H."6H-"?I("<F)"0J6"0J*"0J6"0J-"1)."1)="*2'"*20",,3",,+"($<"($1"./1"./(">:&">:6"+-5"+-,"-)6"-)!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!"GD$"DG!"Ed!"Ed!"Il,":i!"Bq,":i!"Bq-"L~!!!!!!!!%"T~!!!!!!!!!!!!!!!!!"MG!"MG)"Ed)"Ed%"Il)":i,"Bq)":i,"Bq
'"GD'!DG1"311"8,0",,3")*3"++3"*+-"+5:"&'."5-!">>*"5E*"<<(!).(!,.;!,.>!).2">>2"5E+"<<+"89#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!"Mf!!!!!"Mf#$HA#$HA#$HA#$HA#$HA"":=#"99#"7C3":=3"996"7C#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!&!I:!!NK!!Nf!!8y!"I:!"NK!"Nf7!8y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!N"MyK"My2"NV;"NV:"ED<"ED*"j<<"B5!!!!!!!!!!!!$"Tp#$HA#$HA#$HA
,">=*"=7/">>1"'4*"906"--:"++3"++6"--#$HA#$HA#$HA#$HA."WS1"GG("@G+"DG!"ES)"ES#$HA9"42!!!!!!!!8"6C5"?H)"TO)"QO:!6?:!6?!!!!0!@H%!KT
#!MX%!KW'"??!!!!("@A!"GA!!!!3!$S!!!!.!)X.!*X.!/X!!!!.!;a"!6?"!6?!!!!"!@H"!KT"!MX"!KW4"??!!!!3"?@""W@!!!!7!$S!!!!7!)X6!*X1!/X!!!!
%!;a%"@1%"@1%"@@!!@F!!!!!!@F!!CF!!HF!!@F=!%*!!!!7!+,/!34.!%*.!^,.!+,.!34!!!!0"DF0"DK0"DU0"WK0"SF0"FF!!!!!!!!>"873"A:'"MJ#$HA!!!!
w"$fw"8f!!!!!!!!!!!!F"+,D"87F"A:F"MJF"MJ!!!!!!!!j"9fL"Tf!!!!#$HA#$HA#$HA!!!!$"/Z#"0Y$".P$".P!!!!=".X<"/Z<"0Y=".P=".P!!!!#$HA#$HA
#$HA#$HA#$HA#$HA1"3D+"3D."9J'":K."9H("9H1"3H+"3H-">T$"=S0"8K'"8K-"5V-"6V+"7V-"7U/"9N'":N2"2N,"1O/"=S#"=T0"BV!"BV.!9P(!9P.!9P(!9P
0"3K,"2J*!:v*!:v*!Dx!!!!!!!!!!!!!!!!#$HA0"Zh0"Zh0"Zh0"Zh!!Mg!!Mb!!Mg!!MbG"DE!!!!F"DKF"DU2"WK6"SFD"FF!!IJ!!!!!!IN!!IN!!!!!!IN&!IJ
!!!!&!IN&!IN!!!!&!IN!!!!!!9Z!!<X!!BZ!!EZ!!NZ!!Sc!!!!!!Sc!!Sc!!!!H!Sc!!!!H!ScH!Sc!!!!!!!!="nm>"no@"mm?"kn@"ml!"Kc#"Kc!"MS!"MS!!MM
!!!!!!MM!!MM!!MM!!MM)"48("?A$!JX#"K|$!Gb$!=E!!CV#$HAJ"Pr1"^h#"Ms!!!!""Pr0"^hL"Ms!!!!$!K^&"ON'"PP&!K^0"ON."PP(!L`1"QU0!RR!!L`#"QU
#!RR""LJ#"QR!"LJ!"QR!"MN""RT!"MN!"RT,!EC!!EC!!!!!!!!*"/v!!!!8"Y^("_Y6"_Z*"Y_)"^^)"Z^'"^Z("`^7"^^8"Z^6"`Y9"^Z0"7?("II'"CL""II)"CL
$!Lb&!SX"!QU'"Qh."SX%"X`%!@I("BC%!EE%!@I("BC%!EE#$HA,"8-!!IC!!9I!!MK#!J6!!MI6!8I&!HC!!MM#$HA&!Ep%!Ep&"Ea%"Ea#$HA"!Mw!!Dw!!.f"!Mr
!!Fr!!0b*";g1"/H1"+E."3E-"2F$"KR#$HA#"J;)"997"5'-"7C/";//"m;!!!!!"Mz!!!!!!/r#!Lw"!A|#$HA!!!!!!!!!!!!!!!!!!!!!!!!.!B}!!Lw#$HA5":q
!"O}!!Ei!!!!!!!!!!!!!!!!!!!!#$HA0"`k0"`k?"=e?"=h?"=n*!<L!"AC%"GK*"EA)!EE!"KL-"A?."A:*!<L."AC$"GK!"EA"!EE$"KL""A?!"A:!!!!$"KL!!!!
!"A:'"+@4"(?#$HA!!!!!!!!!"J~!!!!!!!!#$HA"!LM!!MM!"8:!";;!!NN"!MM8"7:/"@B0"5;"!LM"!MM7"8:4";;!!NN!!MM!"7:!"@B+"5;#$HA*!BA/!?D5"9A
%"IJ!!MM!!KK!!KK!!MM!!!!%"BB!"EF!"<C#!BA!!?D!"9A!"IJ!!MM#!KK#!KK!!MM!!!!("BB)"EF2"<C5!&|,"9(5"):/"35."350"%5,"242"24*"9(!!!!1"1u
!!!!!!!!!!!!!!!!(!;E3!;E$!GQ#!GQ("1+""1+#!*-"!*-#$HA!!!!!!!!!!!!!!!!!!!!+"14#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-"0B2"0B""M~!!!!!!3w"!M|!!=|!"Cz!!!!!!!!!"Cz0!>>!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!;!mu!!FP9"EN!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"lt!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM!!MM!!!!!!MM!!MM!!MM!!MM#$HA!!!!
!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM
!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM
!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM#$HA'"Ho!"Nu!"Gm-"Cf!!Ot!!Ng("GS!"KK1!>Y!!Nl!!AZ"!Mo!!Ib1">a!!Nm!!?a."@?!!FF
."@B!!KN$"HB)">4,"96+"75)"EA+"63+"93$"E>+"650".1+"<:!!MM#$HA8"-1*"-13"12+"12+"76-"76""Lb!"Lo""Lo!"Lb#$HA#$HA#$HA#$HA!!MM#$HA!!MM
#$HA!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"99#$HA#$HA0"/H."3E1"2F""KR!!!!!"1u!!!!
!!!!!!!!!!!!&"??("??0"99-"403"40'"BA&"BA,"77%"AA&"A@&"A@$">:0">:#!>>/!>>)"442"44-"492"49%"666"662":9)":95"/1<!1N6!3O%"BB,"BC4"/1
"!1N&!3O&"BB'"BC/"97-"99("0-:"1F3!7L5"9I-"IA-"DE*"97-"99$"1F%!7L!"9I$"IA("DE*"<7+"99("0-9"2H3!7L5"9K."EB."DD)"<7+"99$"2H%!7L!"9K
&"EB%"DD."..6"..:"0N%"0N6"7G""7G5"3I'"3F+"99*"DC$"DC)"<7*"<7-"IC%"IC+"99#$HA3"MMU"MM3"--3"--C"TT""TT$"9:1"9:'"7<1"7<%"693"69*"58
4"58!"@A4!@A$":=4":=+"230"232"-10"-12"-/0"-/3"+34"+31".20".2)"?;("FB/".4+"2,*"87%!CE("CE'"?;-"872".4#"FB."-/9"-/#$HA#$HA#$HA)"7*
/"7*3",-0",-6"-80"-8."780"78/"6B+"6B&!C?3"52!!!!,"*/!!!!,"*+4"(~4"(34"(34"(0;"&{;"&0;"&0<"%+("642"64!";:2";:'!;=.!;=.!WNN!WN-"05
2"05("97/"97#$HA#$HA#$HA#$HA#$HA&"TM#$HA#$HA#$HA#$HA."6.(!NM1"25."./)"@=-"6.!!NM0"253"./,"@=#$HA!!!!2"<>0">;!!MM%!IM$!JM!!MM!!MM
,!BD*!DB-!p_(!E6!!ON"!N9!!ON!!OO!!OO!!OO"!H8"!H8!!OH!!OO!!OO!!FD!!D=-!0,!!CF!!OO!!LO!"6@"!ON!"5G!!JN!"16!"=>!">;."-+!"NN!!!!!!OO
!!OO!!OO!!OO!!OO!!OO!!OO!!OO!!}{!!OO!!OO!!OO!!OO!!}}!"}{!!}}!!NN!!NN!!NN!!NN!!!!!!!!!!!!$"Pm!!NN!!NN!"I<#$HA#$HA#$HA#$HA!"LL!!MM
!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM
!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LL!"MR!"Mx!!MM!"My!"Mk!!MM!!MM#"Kh!"Kg1",3
!!!!!!!!!"LL!!MM!!MM!"LL1!.L/!.L+"=='"=='"?>)"?>-"32/"32("?>,"?>'"?>)"?>,"4:0"4:1"33+"33#!7Q."883!9R)"884"/&,"/&,"40/"40-"6.-"<<
#!HF%!HF'"<<&"C1$"HI&"C1$"HI!!Bq!!!!!"LL!!MM!!MM!"LL!"LL!!MM!!MM!"LLM"Cl!!!!!"HX&"UN+"BA0"99+"99#$HA!"Cl!!!!N!Bq!!!!!"Mk!"Mx!!!!
!!MM!!MM!!MM!"My!!!!F"7M4";Y#$HA#$HA#$HA#$HA&"(/A"(/,"79,"79""UN""BA#$HA#$HA#$HA&"63."63&":8*":8*"=?("=?&"@<*"@<&!DD&!DD/"0*5"0*
."63,"630",08",0,"?A)"?A/"<A)"<A)"566"56,"..:"..-!;L!!!!!!!!#"Kx!!!!!!MM!!MM!!MM!!!!!"My!!!!!"Mk!!MM#$HA#$HA:"3a8"3a$"3a""3a:".e
=".e$".e'".e9"5f5"5f%"5f!"5f:"4n4"7u$"7u!"4n)">I(">I,"7W,"7W,"7W,"7W)">I(">I)">I(">I,"7W,"7W,"7W,"7W)">I(">I)">I(">I)">I(">I)">I
(">I8"4f7"4b7"6e8"6Z8"6z5"9x5"8n8"6z5"9x5"8n8"6z5"9y5"8o7"*.8"6v5"9p8"6q5"9r6"8{5"9}6"8p#"8p2"<o2"<o!!!!!!!!4":i4":i#"3e9"3e8"6p
5"8Y8"6p5"8Y8"6l0"8^8"6q5"8_8"6q5"8_8"6q5"8_8"6v5"8m!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(!Ft!!Ft(!Ft!!Ft(!Ft!!Ft(!Ft!!Ft)!Es!!Es)!Es
!!Es$!Jz!!Jz$!Jz!!Jz$!Jz!!Jz$!Jz!!Jz$!Jz!!Jz$!Jz!!Jz!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!$!J}!!J}$!J}!!J}$!J}!!J}$!J}!!J}/!?r!!?r/!?r!!?r/!?r!!?r/!?r!!?r>"&;+"&;/"25/"25/"25/"25/"25/"25/"25/"25/"25
/"25/"25)"@8)"@8)"@8)"@8,"6),"6).!7.-!7.&"AC."30!!!!!!!!""8Y!"6p""8Y!"6p'"8^!"6l""8_!"6q""8_!"6q""8_!"6q""8m!"6v""8n!"9x!"6z""8n
!"9x!"6z""8o!"9y!"6z."*.!"9p!"6v!"9r!"6q#"8p!"9}!"8{!":i!":i!!!!!!!!!"<o!"<o$"4b#"4f!"6Z""6e>"&;+"&;%"EE*":9+"99!!!!!!Wi!!Wi5"*z
!!!!!!=Q!!=Q#$HA""J<!!!!!!!!.!@@-!A@7!-98"4B7!2B!"FE7"-:!!!!!!!!!!!!!!!!!!!!"!LY"!LY"!LY"!LY"!LY)"EX)"EX)"EX)"EX)"EX)"Fa)"Fa)"Fa
)"Fa)"Fan!gen!gem!Rfi!3e!!Mg!!MP!!MQ!!MR!!MP!!Mg5")z."28&":5#$HA#$HA!!A@+!-9#"4B&!2B("FE&"3;!!@@!!!!!!!!!!!!!!!!!!!!!!LY!!LY!!LY
!!LY!!LY!"ER!"ER!"ER!"ER!"ER!"Fa!"Fa!"Fa!"Fa!"Fa#!ge!!!!6!RfY!3e#$HA#$HA#$HA0!774!:>;"84""LM8"-97"4?7")8!"987"$(!!!!!!!!!!!!!!!!
!!!!,"GT,"GT,"GT,"GT,"GT$"LR$"LR$"LS$"LS$"LS)!FR)!FR)!FR)!FR)!FR!!!!!!!!I"dXJ"AM#$HA#$HA#$HA#$HA*!53!!:>&"=6!"LM*"-9$"4?/")85"98
4"$(!!!!!!!!!!!!!!!!!!!!$"GT$"GT$"GT$"GT$"GT!"LR!"LR!"LS!"LS!"LS!!FR!!FR!!FR!!FR!!FR!!!!!!!!J"cKJ"AL#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA7"*23"?=""89<"c_8!6>5"6?%"CB$!DC+!)+
!"MM!"MM!"MM!"MM""LT""LT""LU""LU#$HA#$HA/"1;0"1;,"351"35."250"25,"9>)"9>-"42*"2.1"---"67-"52/"321"-.."210"12-"8,5"//2"//5"0.1"0.
1"640"644"//7"//."9/6".-4"/+3"+(1"3.3"+(1"3.4"((8!*+)"?;#$HA#$HA:"5B'!HH'!H:4!($!!H:!!HH!"5B!"GM!!!!!!NN!!!!("GL!!!!!!NN!!!!""M>
!!!!!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN#"LM#"LM!"LM!"LM#$HA#$HA%"==/"==*"==%";>
."==#"==("==/";>,"AA$"GI""AA$"GI/"/./"22."32#$HA#$HA#$HA#$HA#$HA#"EJ""LY#"8;-"=G#"EJ""LY#"8;-"=G#"EJ""LY#"8;-"=G!!MM!!MM!!MM!!MM
!!MM!!<;4"::3!;;!!=:!!=L"!L=1"=L!"L=#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!M7!!MM!!MM!!MM!!MM!!MM!!MM!!BC!!BC!"BC!"BC
,!BC,!BC,"BC,"BC!"18,"71,!71="18!!CL!!MC+!CL!"MC!!7@7!7@,"70>"08,!70!"08#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM
!!MC+!CM!"MC!!CM,"81!"18+!81="18,!BC+"CB!"BC!!CB'"^P(":A!"ML!!MM!!MM"!LM!!MM!!LM!!MM!!MM!!ML!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!ML!!MM!!LM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!ML#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA0".9!!!!+"9.0".90".90".90".90".90".90".90".90".90".9!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM0"-,0",80",80",80",8?",0?",0$",0"",0$"8,$"8,$"8,1"8,1"8,1"8,0",A0",A0",A0".@0".@0".@!!!!!!!!!!!!
!!!!!!!!!!!!!!!!0"X8!!!!1"*01"*01"07!!!!1"071"07."/7!!!!."/7."/71!3>3!3>1"-9!!!!1"-=1"-=1"-9!!!!1"-=1"-=,!4A/!4A-!4A.!4A#$HA#$HA
#$HA#$HA#$HA#$HA*";B*";B#$HA#$HA3"**3"**3"**3"**3"**3"**3"**3"**,!;s(!;s,!;i(!:i%#GE+"52+"52+"52+"52#$HA#$HA#$HA#$HA!"TH!"LA("QI
&"OI/"65>"04!"044"04+"041"37+"37;"37!"37!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!N{!!!!!!Qg!"Iu!!N{!!!!!!Qf%"Ju#$HA#$HA#$HA,!CC6!8B
!!NN8!3=+"D`!"vM!"zK!"Gg)"+U!$}A$"xD*$tB$"<=)"Fi!!!!)"Fi)"Fi)"Fi,!C`!!!!,!C`,!C`,!C`#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA+"9=!"CM!"GK!"D@)"+-$"ED#$HA#$HA#$HA#$HA#$HA1"9?#"9?&%?{&4?l("=<*"=<,"52."53
+"8?-"8?."/33"/3/"090"09+"86,"86*";B*";B'"JK""JK#$HA#$HA#$HA!!CC!!8B!!NN%!3=!"D`0"rM("zK("Gg<"+U'8H)'"xD@,&;0"<=,"9=,"CM("GK+"D@
<"+-'"ED!!!!!"Fi!!!!!"Fi!"Fi!"Fi!!C`!!!!!!C`!!C`!!C`4"8W#"8W#"IB!"?s/"?s#"IP&">>)"66""KO!!K^!"Mq!"Mp!"Mq!"Mp!"Mj!"Mi!"Mj!"Mi!!!!
!!!!!!!!!!!!'"BJ!!!!!!!!!!!!!!!!'"GB'"BA'"CH!!!!!!!!!!!!!!!!&!BJ!!!!!!!!!!!!!!!!!!GB&!BA%!CH#$HA#"Nc#"Mc""OH""OH!"OS#"OS7"11!!3<
."OQ."OR."JJ#"IF!!!!!!!!!"Mq!"Mq!"Mq!"Mq+!=;'!=;#"Jn#"Jn("@;8"Ym!!!!8"Th*"Ym!!!!/"Th3")03")0#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA&"B)#"I)%"D)""I)("?4)"=)!!MM$"G)$"E)!!MM!!MM-"77'"C7,"75*"86+";1#$HA#$HA#$HA/"0)("A)/"3)!!!!,"Ca,"Ca-"Bh!!!!!!Nm!!Nm
!!Nm!!!!!!Mg!!Mg!!Mg!!!!!"B_!"B_!"Bf!!!!!"Nl!"Nl!"Nl!!!!""Mg""Mg""Mg!!!!!!Nc!!Nc$!Kc!!!!!!Nm!!Nm!!Nm!"B^!"B^!"B^!"B^!!Nc!!Nc!!Nc
!!Kc!!Nm!!Nm!!Nm!!Nm-"B^-"B^-"B^-"B^,":q!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"?D(";8%!OM'"VR+"::-.=9%.=9#$HA#$HA#$HA
#$HA#$HA:"5B'!HH'!H:4!($!!H:!!HH!"5B!"GM!!NN!!NN!!NN("GL#"LM!!NN!"LM""M>!!!!!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN
!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN#"LM#"LM!"LM!"LM#$HA#$HA#$HA#$HA!!N_!!Nc!"FP!!@F!!N_!!Nc)"FP/!@F""IY!"MN""MM%"IZ#$HA#$HA#$HA#$HA
#";p"";p"!;s#!;s!">}!">}*"+@+"+@!">{!">{"!;s#!;s!">}!">}#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!f|!!f|!!f|!!f|!!!!7!7e7!7e
7!7e7!7e!!!!7!7e7!7e7!7e7!7e!!!!7!7e7!7e7!7e7!7e!!!!7!7e7!7e7!7e7!7e!!!!7!7e7!7e7!7e7!7e!!!!!!MR!!LR!!MR!!!!&"MU&"MU&"MU!!!!!!SL
!!SL!!SL!!!!!!MM!!MM!!MM!!!!8!f|8!f|8!f|8!f|!!!!!!7e!!7e!!7e!!7e!!!!!!7e!!7e!!7e!!7e!!!!!!7e!!7e!!7e!!7e!!!!!!7e!!7e!!7e!!7e!!!!
!!7e!!7e!!7e!!7e!!!!!!MR!!LR!!MR!!!!&"MU&"MU&"MU!!!!%!SL%!SL%!SL!!!!!!MM!!MM!!MM!!!!1"-*+"84)";2%"C9("<4+":5'"@:'"@9&"A=#$HA#$HA
#$HA)"FB!"NU#$HA#$HA!"9@!"FE!"NR#$HA#$HA6"9@#$HA#$HA#$HA#$HA#$HA#$HA!"Mn""L^#"Jk#"Ja""Jb#$HA#$HA-"3G'!6G'!CJ-"58-"58!"Dz!!!!!"Dz
!!!!1"/1#$HAF")00!?K$!KL"!MA.!4+!!MA!!KM!!?K!")0!!!!!!?N!!?N!!!!!!NN!!NN!!!!!"7?!"7?!!!!!"@H!"@H!"')!":D+":K5":DG"(*!!!!/"@H/"@H
!!!!8"7?8"7?!!!!0"?M0"?M!!!!"!MN"!MN!!NN!!NN!!NN'!HN!!NN!!HN!!!!!!!!!!!!."4-("30("30."3</"4<)!;6(!GF:"54!!SN!!NI!">:!"*+-!/.1",+
1",+'",,=",,2"*,1"-'."5))"?-$"F0""Kc!"Mk!"Mn""Kz!!!!#$HA#$HA#$HA#$HA#$HA!!!!."5))"?-$"F0""Kc!"Mk!"Mn""Kz!!!!#$HA#$HA#$HA#$HA#$HA
/"9:'"9:(">:)">:/"5>+"7>&"?;*"?;'"F=#!IG!"SG.!IL+"F=&!IG$"SG!!IL0"//1"//="*)5")*-"/+3"/+'"128"12."6<,"6<-"62-"62#";p%";p%"EA,":A
."4/'"D=#!CI!"@@#"JD("GJ'!GC!!>A-"AD!"@B!!MA!"MA!!CM.!@M+!6/-"61="16!"15#!K77!7J0".(!"+1!"ME!!BM!!MC+!CM""L9!!M85!9M!!7K4!13#!L;
7"8D)"FB!!NN!!NE!"46-"62!"MD!!UM#$HA'!A>6"98&"IE*"@>!!NG+!45!"84!!PM#$HA)"FC'!@81">B!!NN!!SI!"US!!Ud!!TP!!H;"!MN!!NL#$HA,!35'!HB
!!NI&!D90!?IE"**/"@E*"?6!!NN!"IH!!NO!"HN!"33!!!!7!7N6!9+8!/O7"""!!MM'"?7-"51-"AA!"AA&!GF$"GF1">=!">=*"<5,":5#";p#";p!!!!"";p"";p
-"3<&!FE)!FE4";B)"FL#"LJ&"G6'"?:!"GG!">@!"A?'!D<,"7@!!NN!!NN!"NL!!NN!!KN!!}w#$HA#$HA#$HA+"DD&!BH!"ED)"BH+"<=/"83,"74*"73,!89(!GC
%!JG7"8A$"KF*"EJ%"G<!!NN!!NN!"NM""F:!"CI!!NM"!LN!"FB&"/<!"JF#!CC*":1!!}{#$HA-!@A2!=M""ON""K=!"ML$";4#"/4!"FK&!G>!!NL#$HA!!BL!!=G
!!5?#$HA,":5.!@@!!@@!!9>5!9>#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA5"))0".0*"631"00*"76+";:)"57)"9>%"@E1"57-"9>*"@E2"45,";;#"KP("77
(";;!"KP7"002"5:'"@<("00("5:("@<7"002"5:'"@<("00("5:("@<7"002"5:'"@<("00("5:("@<7"002"5:'"@<("00("5:("@<0"00)">>,"9;!!D9/"00)"33
8"33*"BC*"BC0"<<("<<-"79+"79-"446"441";9(";90"<<("<<!!JF!!JF!!JF*">A0"*4/"::2"Y32"-32"-0#$HA3"*0!!!!!"3*!"3*!"3*!"3/!"3=!"6<&#NM
'"MM+!B@+!DD1"AG!"OM!"LL!"EJ"!LJ"!MM'"IL9"7A#!NO"!NO""=M"!LJ!!MM#!IQ1"EB-"BB2"=A"!LJ!!MM""IL!"8A!!NO"!NO3"=M*"FG&"QI%"QI'"QO1"CF
5"=@$"NO!!HK5"=@$"NO!!HK7"=>'"LO"!HJ#!FG!"QI!"QI"!QO#"CE""=@!"NO'!HK""=@!"NO'!HK'!HJ#"LO""=>4"98$"IJ$"IJ#"FG$"88#"IJ#"IJ'"FG"!LL
"!MM."AI%"AA!"EE!"<D0"CD"!QQ"!PP"!ML"!MM/"@I%"AA!"EE!"=E.!@D"!MM"!MM."AI%"AA#"PE!!JP!"CH"!LL"!MM-"ES!"KE!"EE!":D'"KJ"!PP"!ML"!LL
"!MM+!EN!"DD!"CC!":B.!@A"!MC"!MM"!MM6"9A-"77!"CC!"LK!"GL!"@F"!LL!!MM!"AI*"AA*"EE3"<D!"CD!!QQ#!OP"!LL!!MM!"@I*"AA*"EE2"=D"!AD!!NN
"!MM!"AJ*"AA!"PE%!IP-"BI"!LL!!MM$"ER/"KE*"EE5":D!"KI!!PP$!MM"!LK"!MM"!EN-"CC,"CC5":C"!@@!!MB!!MM!!MM!"9A,"77,"CC""MJ("GL/"@F#$HA
#$HA#$HA#$HA#$HA#$HA#$HA6!8@!!7@!"M>2!<L!!M;!"<FE")-2!*'3")'!")+0">=."@=0!><1!==!">=!"<=!!<;!!==!!ML!!ML!!ML!!ML-"21+"IH%!CC-"<E
-"6/,"573";5&"=G*"21!"IH)!CC)"<E-"6/&";51"=G-"751"*-6"&&/"3*1"/-)!71%"J<$!AH*!EJ@!/8(!DN#!LA$"KB,"83!!N:'"=2!"HC!!N=$!BN!!59!!KM
$"J?!"G?$!B4!!NH/!8N!"N3!"NE-!?K!!KH$!KC%!6N!"NG!!M7%!<M!"N8!"?L#!F?+!DJ"!LJ"!MM'"IL#!NO"!NO'"QO1"CF"!HJ'"LO7"=>"!ML"!MM/"@I%"AA
!"EE!"=E$!MM$!MM0"AI%"AA#"PE"!LL"!MM+!EN!"DD!"CC"!MM"!MM!"CC"!LJ!!MM""IL!!NO"!NO"!QO#"CE'!HJ#"LO""=>$!LL#!MM#"@I,"AA,"EE#!NN#!NN
#"AJ,"AA#"PE"!LK!!MM"!EN-"CC,"CC!!MM!!MM,"CC"!LJ"!MM'"IL#!NO#!NO""=M&"QI'"QO1"CF"!HJ'"LO7"=>%"QI$!ML$!MM1"@I%"AA!"EE$!MM$!MM0"AI
%"AA#"PE"!LL"!MM+!EN!"DD!"CC"!MM"!MM6"9A!"CC"!LJ!!MM""IL!!NO"!NO3"=M"!QO#"CE'!HJ#"LO""=>$!LL#!MM#"@I,"AA,"EE#!NN#!NN#"AI,"AA#!PE
"!LK!!MM"!EN-"CC,"CC!!MM!!MM!"9A,"CC,"=<'"<=&"=<,"<=*"AB&"BB$"BB+"BB;!4U&!HQ!!Ol$"KY%"?K5"9l7"5g!!MP!!MT!!MY!!Md!!Md!!Md!!;:3",-
@!(;5":-!"E)0"*?+!?M!"II+!CR!"NO)"@N,"HH(!DS*"NO4!;:1",-(!(;!":-*"E)6"*?'!>6&"IF/"B?;"46,">=!"640"001"00$!La&!SW"!QU&!La,!SW'!QU
$!Lb&!SW"!QU%!Lb,!SW&!QU+!@I%"CG&!EG%!@I("CG%!EG+!@I%"CG&!EG%!@I("CG&!EG!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MK!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MK!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MK!!MM*"@D#"IF("CI'"BE
*"<>%"DB)"=>'">=*"=>+">=5!:94!;:3";87"79""68"!<9""9:!!9=!!>T)!4J!!!!)!=M)!=X(!>X!!HF&!HF%"D>&"D>5".22".2)"75%"D>&"D>*"8++"8,+"91
#"D5*!:='":=/"3C1"2D."88-"::)"88("::2!:k#!:k!!!!!!!!<!2<#!2<,!B<#!B<7!7<#!7<!!!!!!!!3!41-!BA<"36)"F?!!NN!!;F!"=1!"DE-"69#$HA)!41
!!BA!"36!"F?!!NN4!;F2"=1+"DE-"692!41+!D?:"57*"EA!!NN!!;E!";0!"CE+"99#$HA*!41!!D?!"57!"EA!!NN4!;E4";0,"CE,"99!"9l#"5g5"Fr!"Ht.!>E
,!=O!!MN5!3>6!2>/";E0!8>%!=E'!=O"!MN(!3>(!2>&";E(!8>$":N?">o2"7<."?d*"EZ*"AW(!BE*!DX,!Bz1":N>">k*"7<#"?d&"EZ%"AW*"BE!!Bz&"DW)"7@
2!7@#"I?."47."473%55%%55-";9%">3-">3(!+7)"C=6"0--"0-/"504"50&"eH$"eH2!,I2!,I)"FG)"FI2"'6!"FG!"FI6"'6B!-M!!-M=!1V"!1V6!.U,!.U7!-E
3".1/".1!!!!!!!!!!!!!!!!3"()!"QR!!!!!"QR!!!!)"QR!!!!)"QR)"QR,"30%!ID!!ID*!DI!!DI-!;L""47%"5:"!6<!!6<#!;=#!;=#"GF!!B`&"IJ("IL!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"MM!"MM!"MM!!Z2!!22!!22!!Z2!!22!!223!~E3!3E3!3E!!3E!!3E!!3E!!!!!!GJ!!HK!!IJ!!HE!!HE!!HE!!HE
!!!!!!!!!!GJ!!HK!!IJ!!HE!!HE!!HE!!HE!!HEL!""!!!!&!HK%!IJ!!3E&!HE&!HE&!HE!!!!!!!!'!GJ&!HK%!IJ&!HE&!HE&!HE&!HE&!HE.!?7"!?7("XZ&"XZ
&!NM!!NM(!OP$!OP0",,1")*1"++:"*+:"&')"+55"22("22("N=!"N@!"PA#!LA!!FC)!;</".-2"+-2"+-2"+-2"+-."7=!!!!4"0:4"0:!!!!4".84".8!!!!!!CG
!!HA!!GC("?>#"KK""KK""KK#"KK-"5C("5C/!3P,!:7#$HA'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74
'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74
'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74-"74+"74'"741"74#"KK)"JJ)"KK%"II""KK&"MI("LN""MI@";9+";90!,.3",.3!,.6",.
0!,-3",.3!,.6",.0!,-3",.3!,.6",.0!,.3",.3!0>6",.0!,.3",.3!,.6",.0!,.3",.3!,.6",.5".2,".25".2,".2,".25".25".2,".25".2,".24"EF-"EF
6"CD-"CD!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"-'."5))"?-$"F0""Kc!"Mk!"Mn""Kz!!!!!!!!%!F|%!F|%!F|%!F|#$HA#$HA#$HA#$HA#$HA1"-'."5))"?-
$"F0""Kc!"Mk!"Mn""Kz!!!!%!F|%!F|%!F|%!F|!!!!#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"CD-"CD1"7@+"6<
,"0.'"',!"BA1",3#$HA'"B-!!MM%"F-*":*$"G(+";*&"C-%"D**"<-(">*'"A<*"7-%"C-("A9*";+)";-#"G-+"9*("=<*"8*%"C-'"A<-"5**";*%"F7%"F7("A9
$"E-+"7*!"L*("@9#"I*)";9+"=*'"@9%"E*%"C*%"B-)"<*+";*'">+$"G-%"D-#"H*(">7)"<+$"H**";-%"D*#$HA#$HA#$HA#$HA,"68."38,"78!!MM!!MM!!MM
!!MM!!MM!!MM'"A)("C+)"=5."3)%"E5,"75*";5+"8A,"8A&"C+'"@4)":8!!MM!!JF!!JF!!5D!!@@!!L9!!F<!!6C!!BA!!J3!!E<!!B<!!C=!!C=!!AD!!QE!!HU
!!DN!!FA!!JF!!JF!!JF!!JF!!JF%"Dm!!JF!!5D!!@@!!L9!!F<!!6C!!BA!!J3!!E<!!B<!!C=!!C=!!AD!!QE!!HU!!DN!!FA&"Dm0"8:."3E-"5g%"EW-"3N!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!Ox)!@N"!Lk!!Tz!!!!.!3J.!3J+!;L,!8G.&2>!!M=/"3K/"/I2'.A'!BM*'7A*!:L%!=K*!6F,&6C-!4G."0J+!:I(!AK+!:M
*!9I0&/B,!8J"!KL/!0M.$3E.#0J"!_C)!=J1$0G.$3D/!8H'!FJ)2>.-!8I,!9J'!@A!!!!1!:L!!MI(!AH%!DK(!RE/!1J/".J$!QM!!EI.!2J#!vJ/%1D!%tC-&<B
!!OJ.!XG!!LI!!!!!!!!,"7Q-!5P1(0>-#6F)!=I!!je-!5Q,!6P!!MY!$MA!!MF%!MS!!MH!!MB!!MS!!KA!!MS)!ML%&C?'&C?-35),.74),=9&.D2#%H?%"EE#!GF
$"EE(*=:-06,$!GH001/&!DG(!?L#$HA#$HA!!TK!!QG!!TK#!=I*!6L!!QD"*I9"'L7"!LM!!VL#!II&!EI(!EJ&!EM$!MP"!L~#$HA!!MP!!LM!!M~!!M?!!MM!!MM
!!MM!!MM!!MM!!MM#$HA#$HA#$HA!!Q`!!Q`!!QD!!QE!!Q`!!Q`!!QD!!QE!!M=!!LC3%M=!!MQ"!KC#$HA!!MQ!!MN#$HA#$HAP"9`<"9`;"N`#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA!!LY!!MY#"NY#"MY!!MD!!MD!!QD"!PD!"MY"!M`!"OB!!PD""NZ#"OY!"OB!!PC!!Qc
!!Qc!!QD!!QF!!Qc!!Qc!!QD!!QF,"BT-"AT""BS""BR!!!!!!!!!!!!!!!!!!!!!!!!!"BT!"AT,"BS,"BR!"9S!"9S!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM6"8Q6"8Q!"MT!"MQ!!!!!!!!!!!!!!!!!!!!!!!!/"-s/"-t""@W""@W-"AU-"AU!!@X!!@X-"AW-"AW#$HA#$HA#$HA!!MM,"Bk,"Bk!"Ak!"Ak
-"@j-"@j""@k""@k!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5"9O5"9O!"9N!"9N!"9f!"9f4":e4":e!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!">T!">T0">S0">S
!">k!">k0">k0">k!!!!!!!!!!!!!!!!!"MX!"MX!"OB!"OB"!MY"!MY"!NB"!NB$!GJ#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA-"UM!"Mn4"'3!!!!!!!!
!!!!!!9R!"791"-}#$HA."Qd."Qd."Qd."Qd."Qd."Qd."Qd."Qd."Qd#$HA+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf+"Tf#$HA*"Ye*"Ye*"Ye*"Ye*"Ye*"Ye*"Ye
*"Ye*"Ye#$HA*"Ta*"Ta*"Ta*"Ta*"Ta*"Ta*"Ta*"Ta*"Ta#$HA("SL("T^("^Z)"YU,"MZ("=2."Vb/"Vb!!!!!!!!!!!!("Ty%"EE%"ED$"GG%"ED$"?<%"><0":C
("C@%">:&"C90":9("98$"=G$"G<'"DG%"E>!!!!!!!!!!!!!!!!&"CK&"DL$"II%"KL+"66,"46+!67#$HA%"C?$"FC"!KG*">A+(67,(68#$HA#$HA#$HA#$HA+"74
-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74+"74-"74-"74#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA""@H,"46$!UI!"/>!!4I!!@H#!NK/!@F!!?F&!@>%!FF!!JJ%!JJ!!NN%!JJ!!JJ!!NN!!NN!!NN7"8C!"9D("GC!"HC,"CH!"CI'"CE!!@H!!?H""?G
!!@I%!FF,"CF!"AE%"EE'!CK#!LH0"?J!!MI!!NN#"LH!"?K!"LF'"@I"!JH,"CL!"?B#"DI!"LW!"=N!!?Y!!@O!!Nt$"Kp!"Nb!"Ah!!Md"!GK0"?H&"FF!"7D!!Rh
!!HK0"?I&"FF!"6D!!52>!52#"849"84$!<>4!<>!!>?,!>?#"BF/"BF)!GD"!GD5"Fr!"Ht!"Nf!"Is&"Iq!!NN$!Lw!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA""Uc!"Uc$"9E3"9E;"4@&"4@!!AE!!AE("AE)"AE!!!!$'43&&04$'21!!!!7'439&049'21#$HA#$HA1"=u!!!!!!!!!!!!!!!!
!!!!!!!!'!GD!!ML!!ML*!C6!!ML!!ML#!D5!!MF0"3E("@E("@E!!!!!!L~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"29."29!!!!"!?^"!?^!!!!&!?^&!?^#!9;,!9;%!^Z!!!!"!L~#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA,"46!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!#$HA#$HA#$HA#$HA,"46
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"ML!"MM!"ML
!!P^#!LU!"MX!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB!"ML!"MM""ML!"NL!"ML!"NM!"MM!"NL!"NL!!P^#!LU!!MY!!LU!!OC$"LC!!OB
""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB!"ML!"ML!"NM!"MM!"NL!"NL!!P^#!LU!"MX!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!JF'"?A("?B#"JZ#"IW8"5H#"3D:"3E""3E9"4l#"4l9"4l""4l&"Fm#"Fm&"Fn#"Fn&"DU*"<Q%"Fn1".20"/70"/4!!!!!!!!
!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!NN!!NN!!NN!!NN!!NN!!NN
!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!KN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN#!LN!!NN!!NN!!NN
!!NN!!NN!!NN!!NN!!NN!!NN!!NN!!NN"!MN!!NN!!NM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"LL3";O
"!<M!!Me2"<h"!<f!!!!!!!!!!!!)!(;)!(O)!(z!!!!!!!!!!KL4":M!";N("(;!!Ld3!;d!";e)"(O!!!!!!!!!!!!)"(z!"=^1"<Z!"=r1"<s!!!!!!!!1"<F!"=F
!!!!!!!!+"Bq!"Bq+"BF!"DF!!!!!!!!+"Bq!"Bq+"BZ!"BZ!!!!!!!!!!!!!!!!!!!!!!!!!!AA!!!!!!!!0!@@!!!!!!!!!!!!!!!!."4I."4J/"2H/"2H,"7y,"8y
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"2:/"2:!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"C~-"A{-"57-"570"/60"/>."17."170"/I0"/I."26*";;*";;*";;
/"013")0*";=*"<=."46/"///"0/,"39,"49#$HA1",,!"Fh)"GL+"Eh!"HM!!!!)"Gs!!!!!"It!!!!!!!!!!!!!!!!!!!!."A~!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!2">w!!!!,"Dx!!!!!!!!!!!!!"@w!!!!!"Ew!!!!!!!!!!!!3";y!!!!5"9y!!!!!!!!!!!!!"=y!!!!!"<y!!!!!!!!!!!!4":y!!!!3":x!!!!!!!!!!!!
!"=y!!!!!"<y!!!!!!!!!!!!3";y!!!!7"9y!!!!!!!!!!!!!"=z!!!!!!!!!!!!!!!!3";w3";w!!!!5"9w!!!!!!!!!!!!!";w!!!!!";w!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"H@'!_H""rF)":4("aF)"XD5"RE+"e>'"92-"30)"50-"20+"93
+"dC,"XB(";4*"921"OB6"JE-"XA2"TF-"Z<#$HA+"e=3"ZA)"jG)"jH/"42,"713"ZF&"lC."71."85,"90-"9.)"hJ3"TE0"42."_I-"bC-"90+"=70"1,."42)!@A
+!=M!!ZI!!^K"!RM!!OM!!PM(!RM%!FI!!fJ/!3J-"7C!!m@"!JL#!JL(!;J(!=K,!;J"!TK!!TH-!5L!!KK%!GK!!OK(!<L+!6L"!GL"!LL&!AL!!LL#!KM!!KM!!XH
!!sG!!YC!!GM.#6H,!8M!!SM-!3K(!=K"!JJ#!OJ(!=J%!QI&!CK(!9M.!5M,!6L,!3I+!7I+!7I*!9I!!HL&!>M!!fM.!2L$!XK(!DK.!5I0!/F0!1M,!6L!!dM!!dM
!!dM"!cM!!pI"!qJ"!qI"!rJ&!?L"!oK"!cJ!!`K!!YG!!_I,!1L"!JK!!QM)!:F(!;F*!<E)!;F!!!!0"/H(!>M(!>M(!>M(!>M(!>M(!>M(!>M(!>M#$HA#$HA#$HA
#$HA#$HA#$HA0"/60"/6-"69,"69-"79+"79$"=@."=@&"EI$"EI'"BI&"BI'"DI$"DI'"8@0"8@#$HA#$HA#$HA#$HA)!<O+!:S1!.Q-!4S)!9T#$HA#$HA#$HA#$HA
#$HA!!^S!!QS!!MW,!5Q*!<S*!:U!!dK"!EY!#^?!!QV&!PW-!5P!!jW!!kH!!MT!!M`!!d_!!WN"!PB%!^W!!X^!!^M"!L>!!xC!!_Q!!WN1"-G/"0F/"/G."1F!!MB
$!EI%!FH(!>M*!<L#!KH(!?M#!GI*!<J'!;I."5J&!BL(!CO"!KM&!GH"!KB'!8J!$M7'!?M!)L7!!od@!op#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
*"AA$"AA'"A9'"A9("A8&"A8!!QA!!QA#"B>*"B>+"2,+"2,""D@)"D@""DA)"DA""BB+"BB("255"25)"86."86&!C:&!C:$"GK$"GK*"=H("=H'"DH$"DH(">D)">D
$">@-">@$"=B."=B$"=B."=B#";=1";=#$HA#$HA-"5--"5--"5--"5-#$HA#$HA&":</":<.";=&";=#$HA#$HA&"257"25&"257"25$"AJ*"AJ&"CI&"CI("AB&"AB
&"D?%"D?'"BI&"BI'"DI$"DI'"BI#$HA3"1;+"1;/"1-/"1-2",11",12",41",4+"&(>"&(#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA."32."32#$HA#$HA
!!MM!!MM."011"01#$HA#$HA#$HA#$HA#$HA#$HA#$HA)"0A&"UN$!OP,"9>-"99,"87+":;,"870"11/"34/"220"11/"2./"25!!IM"!<5!"@<(!ZY&!KL"!VJ!!UV
!!LR!!CB!!=>9!IM-!<5.!@<D!ZY5!KLA!VJE!UV6!LR*!CB1!=>!!FC6!FC!!!!4":y!!!!5"9y!!!!!!!!!!!!!"=y!!!!!";y!!PS!!Qc!!QF!!NR!!PR!"OF!!Qc
!!OR!"OT!"OT!"QS!"OU!!Oh!!QN!"QZ!"PN!!PS!!Qc!!QE!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!#$HA!!QR!!Qc!!SG!"PP!"PS!"OJ!"NY!"NN!"NS
!"QQ!"QS!"OO!!Qd!!NH!"PQ!"PP!!QR!!O`!!OE!"QY!"OR#$HA#$HA#$HA/"::&"::!!MM!"LL!"Ld!!!!!!!!!!!!!!!!!!!!3";N4":e!!!!!!;N!";e!!!!!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!"ML!!MM!!MM!!MM!"ML!!MM!!MM!!MM!!MM!!MM""LL!"Ld!!!!!!!!!!!!!!!!!!!!("(;("(O("(z3";N3";d!!!!!";N
!";e!!!!#%G=*":F$$G<(!Ff!!LV")K9"!HV'!KB#!DS'!@I#!KF!*M;#!H<(!EO!$K;"!EK#!IN,"98,"98)">4#"E2/"26."47."47,"6?,"6?,"6?)"<@)"<@)"<@
'"A1%"?C#"FD,"62/"26."87."87."87/"26&">=&">=!!JF&">=0"350"35+"71-"IC+"99'"89'"89#$HA'"554"<=,"80#"G_&"CG,"B?$"H=."47#$HA#$HA-"<6
,":;!"eG#"IE)"==&"hE/"O7)!_@,!U<!"LDM"H5*"AB."56*":?-"/-*">C#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA*"98*"98
(">4'"A1."26-"47-"47,"6?,"6?,"6?*"<@*"<@*"<@'"A1+"?C&"FD-"62."26)"87)"87)"87."26+">=+">=#$HA+">=,"35,"45-"71%"IC+"990"890"89#$HA
/"55+"<=,"80%"G_&"CG-"BD#"H=-"47#$HA#$HA2"<6)":;8"eG#"IE)"==0"hE="O76!_@:!U<""LDB"H5$"AB."56+":?2"14'">C#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA/"9$("9:3"12."9:3"*,3"*,#$HA!!!!!!!!!!!!!!!!!!!!!!!!!"`q)"_r!!!!!!!!!!!!!!!!#"dw*"cv!"fs!"gp'!BO&"M:!!JF!!JF!!JF!!JF
!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF-"32-"32.!0N,!9K(">E'"FD)"@H!"FI!!76"!57""64!!77!!76#"22+">?*">?)";;
*"<<&"CW&"DW&"CZ&"DZ-"8+-"62+"7S)"8K%"Ee#"IS."94."33-"48&"C5."5E*"fl!!!!*"fm,"gm+"7g+"7g0!>^!!>Z(!Fg!!Gg)!Ee!!Ee'!Gm!!Gm!!!!!"Md
!"LL!!!!!":d!":M!!!!!!!!4":d4":N!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!NN!!NN!!NN
!!NN!!NN!!NN!!NN!!NN!!!!!!!!""LM""Ld!!!!(!(;(!(O(!(z3!:M3!:d!!!!!":M!":d!!!!!!!!!!!!""LL""Ld!!!!!":M!":d!!!!3":M3":d!!!!!!!!!!!!
(!(;(!(O(!(z""MM#"MN#"MM""MN,"LM,"LM""MM#"MN#"MM""MN,"LM,"LM%"IB'"GA!"ML!"MX!"OB!"NN!"MN!"LB!"NY!"NN!"NM!"QP!"MM!"NO!"MY!!NH!"NV
!"NL""MK!!Q`!!QG!"NO)"@G*"@G""PL#"Oa!"LE!!QQ!!OP!"QG!!Qc!"ON!"PM!"QQ!"QP!"OP!!Qf!!QN!"QT!"QS!"PS!"Qc&"LE!"PR*";;,"9D*"8A+"><)";<
."7?+"><+";<!"PQ!"QL""PL!"PR!"QP!"QP!"QQ""PK!!NL!"MV!!MM!!JF!"ML!"ML!"MM!"MM!"ML""ML!!P^#!LU!"LX!!LU!!OC$"LC!!OB""HA!"NX"!KU!!NN
%"MF!!MN!!QO!"MB""IB!"ML!"ML!"MM!"MM!"ML""ML!!P^#!LU!"LX!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB*"fl!!!!*"fl!!!!!"ML
!"ML!"MM!"MM!"ML""ML!!P^#!LU!"LX!!LU!!OC$"LC!!OB""HA!!NY"!KU!!NN%"MF!!MN!!QO!"MB""IB&"BD%"CC"!LM!!Md!!!!4!:M3!;d!!!!!!:M!!:d!!!!
(!(;(!(O(!(z!!MM!!Md!!!!4!:M4!:d!!!!3!(;3!(O3!(z!!:M!!:d!!!!4!:M4!:d!!!!!!:M!!:d!!!!!!MM!!Md!!!!3!(;3!(O3!(z0"yy<"yy/"yyA"yy!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!3!(;3!(O3"(z3!:M4!:d!!!!!!:M!!:d!!!!!!MM!!Md!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM"!LM!!ef"!ef!!ef"!ef!!MM!!LM!!ef"!ef!!ef"!ef!!LM!!LM""MM#"MN#"MM""MN!!!!!!!!!!<U!!!!2!<U
!!MC!!<C2!<C2!+2!!!!!!<H2!<H!!!!!!!!!!!!2!+|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"bd#"bd#"bd
#"bd#"bd#"bd#"bd!!!!!")|!!!!2"'{!!!!7"(z!!!!E")}!!!!!!*{!!!!5"'y!!!!8"'|!!!!F!*|!!!!!!(z!!!!8"$u!!!!5"&x!!!!H!(z""MM#"MN#"MM""MN
""MM#"MN#"MM""MN""MM#"MN#"MM""MN*"OO!!MQ!"QP!"NT!"NO!"NX#$HA!!!!!"Mq!"MF!!!!!"Mq!"MZ!!!!,"7i,"7<!!!!,"7i,"7R!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ!!MQ#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"Gl'"Gm#"JY#"Ma""JU#"Ht#"Ht#"Ht#"Ht
#"Ht#"Ht#"Ht#"Ht#!Ht#!Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht#"Ht!!MP!!MV%!Ei$"Gg#!HS#!IS#!HQ$!FQ'!@Q%!DP$"Gs$"Gs$"Gs$"Gs#"Kg!"Oe
""QW!"Pj""QW!"Pj""QW!"Pj""QW!"Pj#"QY!"Ni#"QY!"Ni#"QY!"Ni#"QY!"Ni"";O#"LY!!!!!!!!!!!!!!!!!!!!!!=^)!=Y$"Sj!!!!!"Sh!!!!0!>>!!!!!!!!
("FK'"GK'"GK*"C@*"C@*"CA#"HL#"HL#"HL,"75!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^!!r^""KY#"HA#"HA#$HA#$HA#$HA#$HA#$HA!!!!
!!!!!!!!!!!!!!!!!!!!"!6Z#$HA<"36)"F?#$HA#$HA#$HA!"DE-"69#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!
#$HA#$HA#$HA,(5~!!!!+#8^+"84%"C`!!!!!!!!+":5!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA%"D<?"HY!!!!E"BYD"CY4"HY!!!!4"BY4"CY
'"DAE"@C3"@CA"FN0"HOB"F:/"G;C"BA3"BA""K6""K6+">7&">72"--0"--0!2--!2-2"9/%"9/7!/E#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM#$HA!!MM
#$HA!!MM#$HA!!MM!!MM#$HA!!MM!!MM!!MM#$HA!!MM#$HA!!MM#$HA!!MM!!MM#$HA!!MM!!MM!!MM#$HA!!MM#$HA!!MM#$HA#$HA#$HA!!MM#$HA!!MM#$HA!!MM
!!MM!!MM!!MM!!MM!!MM#$HA$"@>0"53-#.+&"50""C;'"?=#"?=/"1.1".+2",+,#43/"3/+#54#"@>$";5-#/+("<;($E9%">>!!;f!!!!!!!!!!!!!!!!!!!!!!!!
""PL#"Oa!!LG!!QQ!!OP!"QG!!Qc!"ON!"PN!"QQ!"QP!"OP!!Qf!!QM!"QS!"QR!"PS!"Ob&!LF!!QU!"Oe!!QM!!QZ!!Q`!!PX!!Qc!"MM!"NN!"OP!"MM!"OQ!!Qh
#!LK!"QZ!"QQ!!TX!!Pc!!QG$"GK("BK!!!!!!!!!!!!!!!!!!MO!!Mf!!!!3!)=3!)Q3!)|3!;B!!;B!!NN!!NN!!NN!!NN3!;O!!;O3!;f!!;f!!!!!!!!!!!!!!!!
!!!!!!!!!!!!3!;~!!;~!!!!!!MO3!)=!!Mf3!)Q!!!!3!)|3!;H!!;G!!NN#$HA5"+/5"+/5"+/7"+/8"+/7"+/'"Hq!">U7!/E(!/E=!-C%!-C3"/0-"/05"-0-"-0
'"?;)"?;!":3"":3$"Lt!!!!$"Qx0"/7#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA!"ML!"MX!"OB!"NN!"MN!"LB!"NY!"NN!"NM!"ON!"MM!"NO""ML"!MY"!NB!!PN!!MY!!MD!!NP!!OR!"LA!!P^!!PN!"PN!"PN!"PN!"ON!!PN""NY
"!PD!"MK!"MX!"PE!!QT!"QT%"KB!!P`!"QT#"NK!"QN!"NQ!"QO#"NK#!O^$"MB!!Q`!"NM!!QD!!Q`"!PO!!QD!!QP!!QQ!"OD!!Qa!"ON!"QO!"QQ!"ON!"PN!!QR
!!QT!"QF!!Qc!"QS!"QS!"QS!"PT!"PR!!Qc!!QT!!QC!!Qc!!QT!!QF!"OM!"MY!"PB!!PQ!"NP!"LB!"OZ!!OM!"PM!"PO!"NN!"ON!"PM"!Na!"PB#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!NN!!NN!!NN3!;O!!;O3!;f!!;f!!!!!!!!!!!!!!!!!!!!!!!!!!6v!!6v7"7t7"7t8"5;5"8=""5<"":=
("C:#"H?%"C:%"F>!!!!!!!!!!!!!!!!&"e~5"c~!!!!!!!!#$HA!!!!!!!!!"Lm!"On!!!!!!!!!!!!!!!!!!!!!!!!!!MO!!Mf!!!!3")=3")Q3")|I"KMO$DDC":7
I"22J#45G#DHI"=?D#NK?#HEC#MPH#E?G$=A&"KM+"FG;":7>#109"65,"EI3$;<&"OM0"IF("MR*"FA3"?D3!;E!!;E!!MM!!MM!!MM!!MM3!;O!!;O3!;f!!;f!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"6C,"5P,"5N,"5O,"5O,"6=,"461"741"741"741"741"741"741"741"741"741"741"741"741"741"741"741"74
1"+</",<!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""5l8"5l""4Z9"4Z#"Il#"Il#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA!!!!#!GM(">j!"Ka"!J.#"FH'">L#!IL'"8I!!!!*!9M("9L"!J."!J.*"8L"!J.#"ED#"FH#"ED!"|V("?K+"7?'"66#!GL#!HM&"A9("@G-!35+!77+!77+!77
+!77+!77+!77+!77+!77+!77+!77+!77+!77+!77+!77+!78+!773"**3"**&"CO.!10/!//0!-1)!@I.!102#)+*!69+!776"-))"@8#$HA#$HA#$HA#$HA!!!!!!!!
!!!!!!!!!!MO!!Mf!!!!3!)<3!)P3!){/!?I!!;I""MM""MM""MM""MM3!;O!!;O3!;f#$HA8"e|!"f{("@G'"?K("=:%"E|!&EX)&EX!"Ht%"It-"3M-"3N!"di9"di
'"q{R"qz""Ba*"Ca)"CR#"BR!!!!!!!!!"fy7"fy#"I^&"Hl!"Hl#"H^!!!!!!!!!"FT)"ET#"ET("ET!"Kb#"Kb!"MQ3")?3";P!";R!"MP3")>3";Q!";V!!!!!!!!
!!ML*!;.!!BD!!EB!!H>!!BH!!DB!!BD!!BB!!B>!!?B!".6,!BD!!MM!!MM!"DA>"08)"EB,"BB,"BC+"CD)"EF("FB+"CA,"BB,"BB,"7:.!@A!!MM!!MM!"HB0!>B
,!B>,!BB%!IB-!AI!"BG!"GH!"JB!"BA!"AA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!&DX!!!!*&DX!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MP#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!7!Oq!!!!!!!!!"Hx!!!!!!!!!!!!!!!!!"Qz""PL
!"PR!"QL!"PQ!"Qj!"Qk!"Qm!"Qi!"Qk!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!4")-+"89-"2A+"<?-"46/"334")-3")-/"337"11
0"66!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM)"=l("880#+)*"DF%"GE!!JF!!IF!"E=!"E=!!MM!!MM
!!MM!!MM""KC,"64#"?=%"63.#.,,"57)"C>-"<=%"==!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!JF!!!!*";g*"+,6"*+5"(*#$HA#$HA#$HA!!!!!!!!!!!!!!!!#$HA
#$HA!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#!H`#!H`!!!!!!!!#$HA#$HA#$HA#$HA7!Ms7!Mr)"=l)"=l!"Nl#$HA#$HA6"g~!"g~!!!!!!!!!!!!!!!!!!!!!!!!
!!!!#$HA#$HA!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA""Kt
!"Mn!"Mh!"Mf!"Mn!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA"!N}!"Oj!"O~""Nj0!^}&"Uk!!JF!!JF"!Zy,"Vk!"Oy!!!!+!Ei,!Rp!"Oz*!Qo!!!!!!Fj!"Ou4!<_!"Hh0#;`!!K|!$?t!!Mx
%!dl%!Kv("Vl!!JF#"HA!!!!!!!!!"Gl!!!!!!!!*"Fj!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"M|!"N`!"N{""N`'!B1!!ME0!>L!!LF!!MM"'LG
!!=K!'LG';A3!!!!&"Jm!!!!!"Jl%!KU&!IP$!LW&"IQ."GR+"RO3"JM2"GR*"RO*"JM)"FU)"PP-"WW9"FT0"OO;"WW!"Oy#"Mc#"Mx!"Oc!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ab!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"U{
!!!!!"Tq!!!!!!!!6"Pv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"Kv!!!!!"Op!"KP!!!!!!!!6"PS!!!!!"H}!"Na!"O}
?"ei-"N^!"Ig""P}("Hh#"Q~.!4,.!@A1!=A0!>>,!B;."@:!!KA!!MM!!MM!!MM!!MM*"DH!!MK!!MM!!MM!!MM!!MM&"HD!!HM!!MM!!MM!!MM!!MM*"DA!!IH!!MM
!!MM!!MM!!MM-"AG!"CH!"MI!"JL!"ME!"GJ'"E5!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0!>X!";Z!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!#"HA#"HA!!!!%!GM)!>M+!;M#$HA#$HA+"430"43*"4.1"4.#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!"MF'"?3!"LG/!?K!!MM!!?K!!ME)!=1!!KE1"-<*"=8("=8$"<D/"<D*"@A%"@A2"-/0"-/*"A?*"534".-
2"72*"D;'!C?,"@?/"/.0"/-1".+,"50."55."66,"@?/"<63"/,*"=;""E<,">>/"883"-+!"DF#"GE&"B?$"E@&"E@'"B?""KC-"74-"?=4"633"/--"68#"C>&"<=
-">>#$HA8"65'";A)"?-)"?-)"?-/"'3(!+7&":5#"L7(!F:4"''0"(5E"BH'"@=1"1)3"**3"**2",&3"**3"**3"**3"**3"**&"CN&"CN!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM#$HA#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!
!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!!!-"53-"54-"52-"42,"42,"66,"64#$HA!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA
!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!AA!!AA!!CA!"AB!"BB!!AA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!M8!!MM!!MM!!MM!!MM!!MM!!MM!!CA!!AA!"BB!"AB+!CA-!A@-"AB-"AB!"08-"52-!5/>"07!!AL!!MA-!AL!"MB!!7@
7!7@-"5/@".8-!5,!".8!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM7!7@!!7@!"(+2!*'E")-
3!)'!"M>3!;L!!M;!"<FE")-2!*'3"+'!")+0">=."@=0!><1!==!">=!"<=!!=;!!==#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!!!!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!dd!!dd!!dd!!dd#$HA#$HA#$HA#$HA!!!!#$HA!!Ma!!!!!!!!!!!!!!!!!!!!-"57#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!MM#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
!!!!!!!!!!!!&"GQ#$HA""GR!"HR""GQ""GQ!!dd!!dd#!Ka"!LZ!!MZ!!MZ"!La!!dd!!dd!!dd!!dd!!dd!!dd!!dd!!dd!!dd#$HA!!!!!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA!!!!1"-*,"51+"84)";2%"C9("<4+":5
#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!MM!!MM!!MM!!MM#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!!!!!MM!!!!!!MM!!MM!!MM!!MM!!MM!!!!!!MM!!MM!!!!!!MM!!MM!!!!
!!MM!!MM!!MM!!MM!!MM!!!!!!MM!!!!!!MM!!MM!!MM,"gi,"gi,"hi,"gi!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!!!!!!!!!!!!!MM#$HA!!!!!!!!!!MM!!MM
#$HA!!!!!!!!!!MM!!MM#$HA!!!!!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!MM!!MM!!MM!!MM#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb
!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!Mf!!Mf!!Mf!!Mf!!Mf!!Mf!!!!!!M~!!M~!!M~!!M~!!M~!!!!1!=f2!<f1!=f2!<f2!<f!!!!!!MW
!"MV!"MV!"MU!"MU!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!Mf!!Mf!!Mf!!Mf!!!!!!M~!!M~!!M~!!M~!!M~!!!!!!=f!!<f!!=f!!<f!!<f!!!!!!MW!"MV!"MV
!"MU!"MU!!!!!!MM!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!dd!!dd!!dd!!dd#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA!!M8!!MM!!MM!!MM!!MM!!MM!!MM!!==!!=;!"<=!">=1!==0!><."@=0">=!"(+1",)3!)'F"(+!"<F!!M;3!;L!"M>7!7@3"+'E")-2!*'
!")+#$HA#$HA#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb!!bb#$HA#$HA
#$HA#$HA#$HA!!22""3G""7I""6J""7G""5>""6J!!22""3G""7I""6J!"7G""5>"!6J!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED!"ED
!"ED#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!bb!!bb!!bb!!bb!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!"ML!!MM!!MM!!MM$!MC#!OV!"OD
!"MY$!NC!"MK!"MW!"OD!!QT!"QT%"KA!!PX!"QS#"NK!"QM!"NQ!"QO#"NK#!O^$"MB!"Md!!Md!!Md!!MS!!MS!"MN!"Me!!!!1",<2",O2",}1"=M!";L2"<e!";b
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Lt!"Lu!!!!("As("As("As("As("As("As!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!Mh!"L{!"M}!"M|!"Ih!"L|$"Jl!"Md!"Mg!!Mg!!MV!!MV!!!!!!!!!!<Q1!<Q!!!!!!!!!"MM!"Md!!!!2",=2",Q2",~!!MM!!MM!!MM!!MM!!MM""MM""MM
""MM""MM!"NX"!P^!!PK$!NI!"MK!"MX!"PE!!QT!"QQ%"KB!!P`!"QT#"NK!"QN!"QO#"NK#!O^$"MB!"NQ2"<M!"<L2"<d!"<d!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!'"@l!!!!&!QU!!!!!!!!!"_|#"Le!"Mf!"_|#"Le!"Mf!!_}!!Ph!!Mh!!Ly&"Gg6"4Y="1j!"1j%"4Y!!!!
!!!!!!!!!"UT!"UT!"UT!"UT!"UT!"UT!"UT!"UT!"UT!"UT!"UT!!!!!!!!!";Q3";P!"MQ3")?!"@Z."@X!"MZ."3L!"L4,"75+!87!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Gg!!Ly!!!!!!!!
!!!!/*.1/+02#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!="547">>7"JP5"NZ2"Uc0"Yg0"Yh."Yf-"Ua-"Ua."QX5"FT!!!!>"54!!!!!!!!
6"P^4"Vd1"Zh1"^k/"^h/"Tb/"U`0"Q_6"HP!!!!!!!!="547"><5"FG3"MM0"QV."SW."QQL"#"!!!!#"L4#"K4#"L4#"M4#"I4!!!!#"I4#"I4#"I3#"L4#"L4#"L4
#"L4#"M4#"L4!!!!!!!!!!!!!!9,"!8,""7+"!8,"!8,"!8,"!8,"!8,"!8,"!8,"!8,"!8,"!8,!!!!%!O>%!O?&!N>&!N>%!O?%!O>&!N>%!O>&!N>!!!!%!DC%!DC
#!FB%!DC%!DC!!!!!!!!$!EC$!ED#!FD!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!-!hq8!ZZs!""!!!!<!Vs!!!!6!_{3!b}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0!:E/!;I-!=E/!;G!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!."YC*"`N)"dN)"dN)"eN("fN("fN("fN("fN!!!!("fN("fO("fO*"aK-"^E!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!tY!!tZ!!tZ!!tZ%!pZ%!pZ
$!qZ$!q^#!r^#!r^"!s_"!s_*!k_+!jP!!!!E!MqB!Pp@!Rq?!Sr=!Ur;!Ws9!Yu6!_v5!`w3!bx0!ey0!ey-!h|+!j~!!!!!!!!!!!!%!p|(!m|&!o~!!$5!!'=!!!!
>!xr!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!B!Pq@!Rs>!Tu=!Uu!!!!C!OnB!Pq
@!Rr=!Us!!!!!!!!h!vvc!{|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA4"v`4"v_!!!!!!!!!!!!!!!!!!!!!!!!8"o`H"L_Q"9XQ"9XQ"9XQ">XQ"HXQ"PXJ"^X?"kg7"sg4"vj4"vf4"vi
4"vg4"va4"vZ4"v^4"v^4"v^4"vZ4"v^4"v^4"v^4"v^4"v^4"v^4"v`4"v`#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!!"A'""@(!"A)!"A&!"A(!"A)""@(!"A)
"">&#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HAE+*0-"BK$+K@/A/*!"NN!"NN!-G>0"?H!"NN!"NN!#JH&"IM!"NN!"NN!"KK""ML!"NN!"NN!"GK#"LH!"NN!"NN!$>G&"I?
!"KA!"@L!.)/0"1+."1*$"KB."AKE.*/!"NN!"NN1#>H!"G>!"NN!"NN'"HK!"LH!"NN!"NN$"KK!"KL!"NN!"NN#$LG!"HL!"NN!"NN'-H>!">G!"AL!+K@1A/*!+*0
E+*0-"BK$+K@/A/*!"NN!"NN0"?H!-G>!"NN!"NN&"IM!#JH!"NN!"NN""ML!"KK!"NN!"NN#"LH!"GK!"NN!"NN&"I?!$>G!"KA!"@L0"1+!.)/."1*$"KB."AKE.*/
!"NN!"NN!"G>1#>H!"NN!"NN!"LH'"HK!"NN!"NN!"KL$"KK!"NN!"NN!"HL#$LG!"NN!"NN!">G'-H>!"AL!+K@!+*01A/*D*+2-"BK$+K@/A.*!"NN!"NN!-F>0"?I
!"NN!"NN!$JG'"HL!"NN!"NN!"JK#"LL!"NN!"NN!"GK""MH!"NN!"NN!$=G&"I?!"KC!"@K!/)-0"1*0@2+!*KA!"@L!+)/!"NN!"NN!"=G',H?!"NN!"NN!"FK#"LI
!"NN!"NN!"KK""ML!"NN!"NN!"JH'"HM!"NN!"NN!"G>0#?H,"CK#"L@/".*D,+2#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA
#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JF!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JF!!JF!!JF!!JF
!!JF!!JF!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5!Ou!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM/"?j!!!!!!!!!!!!!"M}!!!!!"Ev!!!!!!!!!!!!."Av!!!!!!!!!"=w!!!!!!!!!!!!!"Ky!"M}!!!!!"Ev!!!!!!!!!!!!."Av!!!!
!!!!!"=w!!!!!!!!!!!!!"Ky!!JF!!JF!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!.!@c
!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%"PP%"PQ""UZ""VZ'!Lk'!Lk'!Ml'!Ml""V`""V`!!!!'"LV
'!Ml'!Ml#"V`#"V`("LV("LV-"QX,"RX)"Xk."Xk#"h`#"i_'!Ml""V`'"LV'!Ml""V`'"LV!!Ow!"Th!!JF!!Ow!"Th!!JFC"CR,"rVC"CR,"rV!!!!!"}_!!JF!"Yp
!"J_!!JF!"CR!!!!!"CR,"rV!!!!!!!!!!JF!!Ow&"Th!!JF!!!!&"}_!!JF+"Yp&"J_!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!JF!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!My!!MY!!MH)!E4!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!FB!!!!!!!!!!!!!!M?!!M:$!J<!!!!!!!!!!!!!!M|/!?y
!!Mt!!M_!"O2!!!!!!!!!!!!!!!!!!MQ!!M=!!FD-!6<!!!!!!A~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!M|!!M@!!M4$!J5!!!!!!Mq!!Kp!!!!!!!!
!!Ms.!@s!!!!!!!!!!Mq!!M5!!M0!!!!!!!!!!!!!!!!!!!!!!MS!!MH!!PA!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM+"RC*"O@,"ZS+"FH#"86!">2#"C7""=.
'";4)"E2'"=6#"57#!A?""86$"@3""?0!"C3#"A4#"=>""J3&"PB$"9D&"Pn$"?>$"E6%"MF%"O:#";0%"ST!!MM!!BC!!BC!"BC!"BC,!BC,!BC,"BC,"BC!"18,"71
,!71="18!!CL!!MC+!CL!"MC!!ML!!BC!"AB!"AC!"BC,!BC-!AC,"BC,"BB""07,"71,!61="18""AK!!LC+!CL!"LC!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!."3T."3S0",2!!!!!!Jv'!A?'!A?'!A?!!QO!"QO#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA/"ju#$HA#$HA#$HA#$HA,!6M/"4I8".+7"/+(".*?"/*#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA*"dO-"kK&"GD&"^C&"^C,"b;."Z9%"92#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA!!MM#$HA"!Br+!Br#$HA#$HA!!P{$!Mf*"Iz!!!!"!Y}.!Y}!!P{"!Mf""Iz!!!!!!!!8"2A8"2A9"1A!!!!%"2A%"2A%"1A@"<I!!!!!!!!+"<I!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"Cl!"Cl@"<I+"<I!!!!!!!!!!My!!My-!7L!!Ft1"Ll+"Ai#"Ai!!!!!!!!("<s+"<^("=e-"9s#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA&"CN&"CN
#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA#$HA#$HA#$HA#$HA!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ru!!Mh!!Co!!La!"DW!"DC!"F`!"RR!!!!&"Rf6"Fr!"M_!!!!!!!!!!!!!!!!!!!!!!!!!!!!2!<Y("&32!<Y;"=&
!"FC3"872!<Y!"FK!"FK*"DA!"<P!!VN!!SN!!!!!!!!!!!!!!!!!!!!!"7OC"+7!!!!!!!!!"Mi!"-7+"C&!"7W;"37!"7|*"DA!"FC!"<T$"JJ!"Cg!"MJ!!Jd!!MW
!!Md#$HA!"MN'"Ga/"?^'"Ga/"?^!"MU!"HY!"8K!!MM'"GR!!M`.!@Y!"MX!"JZA!;c!"MM!"MZ!!AW("Fm("Fm!"Fm!"MN#$HA!"Fm-!AW'!;c$"JZ!!@Y!!M`!"GR
!"MU#$HA!!Md!!MW$!Jd!"MJ+"Cg!"JJ!"?^("FB!"DA!!MM!"MX!"MZ!"MM!!MM6"8K!"?^7"7G9!SN!"DA2"<T("FK!!<Y("FK6!VN7"7|7"7W!"377"7O!"C&("FC
!"=&!!<Y$"87!!<Y!!<YA"&3#$HA!!!!A"-7!"Mi!!!!!!!!!"+7!!!!!!!!!!!!!!!!!!!!!"Ga!"Ga&"HY#$HA#$HA!"6d!"7e!"7f!"6a!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"85/"?^!"8K!"?^6"8K!!MM!!MM!!MM#$HA!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!%!FM!"ML""LL""LL*!<L%!FM""ML$!HM)!?M!"MK""ML-!5M,!7M-!6M%!FM'!@M!"NL!!MM.!5M-!5M,"3K0"3K-!6M*";L+!;M*!;M
-!5M/!2M-!6M/!2M*!;M+!:M/!2M!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA!!C`!!C`
!!C`!!!!!!C`!"Fi!"Fi!"Fi!!!!!"Fi!!!!'"ED<"+-+"D@("GK,"CM,"9=0"<=@,&;@"&;'"xD'"ED'8H)'"H)<"+U<"+-("Gg("G@("zK("GK0"rM0"?M!"D`!"D=
%!3=!!NN!!8B!!CC#$HA,!C`,!C`,!C`!!!!,!C`)"Fi)"Fi)"Fi!!!!)"Fi!!!!$"ED)"+-!"D@!"GK!"CM+"9=$"<=*,&;*"&;$"xD$"ED!8H)!"H))"+-)"+-!"Gg
!"G@!"zK!"GK!"vM!"?M+"D`+"D=8!3=8!3=!!NN!!NN6!8B6!8B,!CC#$HA""NO""NO""NO!!!!""NO!"NU!"NU!"NU!!!!!"NU!!CC)!EF!"?6"!tF"!AF!!!!("ED
9"*+"!AB!!LG("//)!xF)!EF(-?$("?$("xD("GD6#&L6"&L$2#+$"#+9"Z+9"/+!!!!!!LG!!vC!!@@!"?Z!#FG!!NN8"*66"9:#$HA!"NO!"NO!"NO!!!!!"NO!"NU
!"NU!!!!!!!!!"NU,!CC"!EF0"?6-!tF-!AFX&/+#"ED-"*+-!`N#!LG8"g;"!xF"!}F)-?$)"?$!"zD!"~D4#&L4"&LI2#+I"#+("b+("/+!!!!#!LG/!sC/!@@0"?Z
0"??!!NN."*6!"9:#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA$"MC*"fd#$HA!!JK
"!LL!!NO!!NO$"JA1"-*&"C1"!8,("fN("<4+"843")2!!La!"LW!!La!"LW+!?I""JW"!Ii+"BC"#MP""Lc-!@R!#Ma!#L`#!>I"!AC""@R#"JW""MQ""Mb$!Ii!"Lc
!"K`0".0!!!!!!!!!!@I,!@I!!Lr!"Jz!!Kr#!Jz2!;j+!=m!!;j%!=m!!JS""K`#!JR!#JX#!GB!!?O/!?O#"GH!!!!!!!!-&6P!!!!2!4b'!4b6!6U!!6U(!@~!!!!
"!IV*!9a*!9a3!4K&!4K!!!!*!97&!<A'!:9+!8:)!:<+!7B(!?<$!<C.!42/!26-!5<*!9>*!:9#!CB'!;:+!:8,!02$!FB,!77+!78(!;<%!AB,!3;)!8=,!:;+!9=
+!44(!9:-!2A*!:E%!85-!2=-!9<+!75-!43+!23-!69-!23!!HA(!98!!CB!!A>+!77+!87!!@>%!??!!FB,!78/"'3/!///!//+!88*!9J#!H`#!H`!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!LN!!LN!!LN!!LN!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!("HQ!!!!-"6T-!6U
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM2H+&!1J=!$MJ!!JM!$=J!2&+%1I=
!!MM!!MM!!MM!!MM!!=I!$MJ!!MM!!MM!!MM!!MM!!JM%!IM!!MM!!MM!!MM!!MM!!MI2%<I!!MM!!MM!!MM!!MM!!I<I3%)2!<I%!IM!!MI%!I<3!)%0".90".90".9
0".9#!Fe#!Fi#!Gs#!Kz$!Fe$!Fi#!Gs!!Jz.-12.-12!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!"!H_#!H^9!1x7!1z%!1|#!0|!!!!!!!!!!!!!!!!!!Le!!Lp!!Lp!!Lp!!Lo!!Lq!!Lq!!L{!!Lo!!Lq!!Lq!!L{!!Lp!!L{!!L{!!L{,&7=
!!Ir!!Ir&!Ir&!Ir!!!!1!9<"!9</!:>$!:=1!;L!!:N0!<;!!892!>m!!>m!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2!>B!!>B!!!!!!Om!!OQ!!!!2!-Z!!/A!!!!
!!!!2!>m!!>m/!:;$!:;2!>Q!!>Q2!>Q!!>Q2!>B!!>B2!:A!!:B!!!!!!!!0!<V!!<V0!=}!!<}0!-}!!!!!!!!!!!!!!!!!!!!!!!!!!!!0!-X0!<k!!Kj1!;k!!<k
!!;k!!<l/!=l!!<k0!<k!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM+)>C!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!;P1!<P!!;P1!<P!!!!0!-W1!+?0"-8!!!!
!!!!&&E?"!>F1!>F!!!!!!LP!!;P1!<P!!!!!!!!!!!!!!!!*!<Y'!<N!!MM!!MM!!MM!!MM'!<Z*#<J!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM3!)+1!-0/!14!!Lb
!"Md!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!Mb!"Ld!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM,'6:+'6:-!@Y+!BU!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM3",;!!@N!!AV!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM/!0D.!0D+!?S(";X-!34
*!9;-!34*!9;)!>>)!>>*!9;-!34%!>>*!9;-!34%!>>,)67+)67#!?S*";X-(98/%0:1.+.2.23J"p}!"p}'!MR!$MV,#LV!!MR2!TY"!Td.!Td!!TY2!8F(!2R"$FV
#"Jh'!8D""Fd20+,.+46#!8F3!2R*!99*!99&!@@3.+-'!@@-!4I-!3L1!+;1!,=/*46!!Mc!!Md!!Md!!Ld!!Lc!!Md!!Md!!Md/-56#!Gu!(K^!!Hq##Ka!#Of!$Ko
&!Hp#"Km#!Gl/!/S1!/S'#8B-'A9(":L/$J;#"J`$!DW""KS""DV""KU""MO""Ja)"EW""Ka$"Dk+!>T1!?V(!>T!!?R)$<()$<()$<()$<()$<()$<()$<()$<()$<(
)$<()$<(!!Oi!!Os!!O^!!Ox!!Os!!!!!!Oo!!!!!!O^!!Oo!!On!!Ot!!Nx!!!!!!Os!!!!)$<()$<()$<()$<(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!+!;Z*!<I-!5_.!1h'!AJ,!9I)!<a1!/Q'!@Y.!5M/!4E-!6a-!5^+!7W)!>K1!.I2!,G!!@a&!GH-!;T/!3U+!:F0&,?(!>B0!.E$!Ee
2#,F(!@I(&@>'!DA)!?S!"TQ,!7F)!?E3!*E)$<()$<()$<()$<()$<()$<()$<()$<(.%>H."=G-!-6$!6R3"9_."13*"46"&Jv$&IZ)"EE)"6B9&5W(!B;.!<<#!HG
'!BG#"G~%&Gp8$Lt!!!!'#@?!!Pp!!!!2!<t!!<t2!<t!!<t2!<t!!<t!!!!*"`N)"dN)"dN)"eN("fN("fN("fN("fN("fN("fN("fO("fO*"aK-"^E+'78+'78!!Oe
!!Oe!!Oe!!Oe!!Mc!!Ld!!Lc!!Md!!Oe!!Oe!!Oe!!Oe!!Oe!!Oe!"Of!"Nf!!Oe!!Oe!!Oe!!Oe!!Oe!!Oe!!OT!!OT!!OT!!Oe!!OS!!OT!!OT!!Oe!!OT!!OT!!OT
!!OT$%BA.%BA!"O`="O`'(;>1';>!!Ox!!Ox"!Nx!!Nx!!Ah!!Ah!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Oj!!Oj!!Oj!!Om-!Cv!!!!!!Om!!Cv!!!!!!!!
!!!!!!!!!!!!!!!!!!Ox!!!!-!7a!!OP!!OP!!OP!!OO!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!H`!!H`!!!!
!!!!!!Nx!!Nx!!BE!!BQ!!BE!!BQ-!Cm!!Cm!!!!!!!!!!!!!!!!-!Cm!!Cm!!!!!!!!-!Cm!!Cm!!!!!!!!!!!!!!!!!!!!!!!!!!Nd!!NO!!Nd!!MT!!Nd!!NT!!Nd
!!NT!!Nd!!NT!!Nd!!NO!!NT!!NT!!Nd!!NT!!NT!!NT!!Nd!!NT!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Lv!!Lv
!!Lv!!!!!!Lv!!Lv!!Lv!!!!!!Lv!!Lv!!Lv!!!!!!Lf!!Lf!!Lf!!!!!!Lv!!Lv!!Lv!!!!!!Lv!!Lv!!Lv!!!!!!Lf!!Lf!!Lf!!!!!!Lf!!Lf!!Lf!!!!!!Lf!!Lf
!!Lf!!!!!!Lc!!Lc!!Lc!!!!!!!!!!Lt!!Kg!!KY!!Lt!!Lt!!Lg!!LY!!Lt!!!!!!Lu!!Lc!!!!!!!!!!Lu!!Md!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Om
!!Nb"!Nb!!!!!!!!!!!!!!Om!!Cm-!Cm-!7a!!!!!!!!!!Om-!7a!!Om!!Oo!!Oo!!A`/!A`!!!!!!!!!!!!!!!!!!!!!!!!"!Ky!!Jy!!!!!!!!!!!!!!!!!!!!!!ON
""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON""ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON
"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"NN!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON
52*+0-44!"CG0"CG##CC+"CC!!!!*"=Q*"=Q*"=Q!!!!5",<4&,62,/0*&=A*&=A-.66/-56-)8;.)8<!!!!4"7v4"7v4"7v!!!!&"7w&"7w&"7w!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!.!JO!!JO(+KH3*KH!"MS!!!!!!!!!"MS!!!!!!!!2#-:+";D0"1=+";F'"Fd""J`&+>;/!8D""Jh'$FV!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
"!JK%"FQ!!!!!!!!!!!!!!!!#fIM"!HR!!!!!!!!!!!!*!1:-*11-,12!!!!!!!!!!!!!!!!/!Tw#!Tw3"(10",84"'3#!HK-!:E!!!!!!!!!!!!#"Nl/"Bl#"NT#(NG
""Al!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!Eb!!Hh!!!!!!!!&!CS$!?X"!9G$"Kn#"@d""Oq5#(A%!Jh*"@d!!M;#!AY%!FO*!BN%!>I&!FH&"?F$!MN'!DW
!!HX"!DV%!=T'!?C-!:U"!HV"!GK0":E(!FQ&"?S"!DU-">I$!>T&!BK/"@Q"!GO""E_""ER$!Ki""GZ"!G`"#GM"!Gs""@Y""6G""NO""O`"!Ob""Ov*DIi""Ok#,Ld
!"O}#"On""HO0"?L.$AM.+AV0#9W,!CF*"BM*"DT'"HW$.KU.#3?!!!!!!!!'"9H2"7J7!5`9!0F:!(M"!6b$!0E%!(M!!M~%!M~&!Fl$!Fl!!!!!!!!"!IY*!IY,)79
,)79-!@6""GV$!5I&!IG""Ob$"G^#!L_"#Om($?V("GY"!Mw*//?'!HW""Lg#!7G#!L9""K^"!63&!Ii""Of"";L)"FY""Of"(AV'"H^""O`""AL:"5^&"If&";F/"BT
/(BG!!/D>!0E"!IY*!IY1*.:+/:.!"BT!(BG.'5<("AP("Ah-27=.'5H."5`/"Bl/-1.!"Bl1+0.!!!!!!!!1!//.!4;#&;@&!Ew!!!!!!!!"":s""%0#!FC"!O~!!!!
!!!!!!!!!!!!!!!!#";?%!Jv!!!!!!!!!!!!!!!!!!!!!!!!$#>t!!!!!!!!!!!!!!!!!!!!!!!!!!!!"!Kq-"B}!!!!!!!!!!!!!!!!!!!!""O~!!!!.)8C$!Kz!!!!
!!!!!!!!!!!!$8Kg"#CE$!Hc#!Oh"!Or"!Ov#"Ls#"Mo$!KI0"065":u!!!!/!@d,"?Y6"935!0L(!F=+"6:+!5L"!F`"!L}!!!!"!;j%"JJ""Of!!!!!!!!"">}%"Jd
!!!!%"Lu$"O~"#Mx$!KS"!Ld"(OR""Oo""HZ$!KE+%DV$#K`&!IM*&8=!!M|!!!!!!!!!"My!!!!!!!!"#Kd!#Nv!$Ms!!!!!!!!!!!!!!!!!!Mh"!Ms!!!!""Kh!!Mu
!#Mr!!Mh"!Ms!!!!""Kh!!Mu!#Mr120/+!@G#!KC"!KI""E`"!:`#!LR""ON"#Nj#"O`""Fo$"KE%"IT"'OS#"Ow!!!!+!DT""PV"#Oi!!!!!!!!1!>?)!FX%%JU#"Lz
(#>r!!Li!!Li..1,0+01(!Ea"!A~#'A?$!Gq!!!!!!!!#"AL-!,0-!B|"#Iu"!Fp!!!!!!!!!!!!!!!!""06+!DY"!Ox"!Pw!!!!!!!!!!!!!!!!&"9>4/;c""Nd%"Ok
!!!!!!!!!!!!!!!!"$<~4%;F#"Nd"!Oy$"O~!!!!!!!!!!!!!!!!%!I6""Me!"Nt##O~!!!!!!!!!!!!!!!!+!@L,"CM""Oc"!Ox!!!!!!!!$"Ow""Fc2!:;>"192!<K
!!!!!!!!%"Jb7"7E!!!!-!-6!&5W.#4D-#4D-!36+!>C(!4+1!091!091!09,#.,!!!!"">@"">@"">@!!!!""<?""<?""<?>"Fi""Fi!!!!!!!!+"2.-!/-*"<>""XH
""XH+"9D,"6A-"5=."=C*"=C'!EK/"BE/"Bl%(>9*(;@""Ol!"BE.+56/+46!"Nd""Od/,460+35)*:3*&6<'"@j!"9z'"Af4";f0"9M)"9L4"2W+"2W!!!!,!C|,!CP
!!CP!!C|!!!!!!!!!!!!'!;G+!;H)!:9)!<G)!<D-!7<!!LM!!LL!!LL!!LL!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"Mm!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!("Mm#"N_#"L4#"K4!!!!#"L4#"K4'!/R'!/R'!/R9!0R9!0R9!0R&!;}&!;}&!;}/!:}/!:}/!:}*$@>'$@>2".G1".H."9Z)"9Z8";G#";G#"Ny
#"Nd#"NT!"Bl!"Nd#"NT!"F>!"NN&%IH';<2!"II!"NN!*IC!#DJ!)2?!#JJ!"NN$"KJ)"A4*"EJ;%4?$"KE&"?4'"HH<+3=,!CS,!CM,!CP,"CL!"CL!!CP!!CM!!CS
!"JD!"NN+$DJ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1.-31.-31.-31.-31.-31.-31.-31.-31.-3!!!!!!!!!"JJ!"NN$$KJ!"DJ!"NN
$)KE!%3@!%II*;?3!"NN!%II!%3@$)KE!"NN!"DJ$$KJ'">3!"JJ*#EK!"NN!"JD<+3<'"HH*:@4!"NN!"HI!)2?*"EK!"NN!)ID$"KK)"A4!#IJ$"KE!"NN!#DJ&%IH
;$4@&;?2!"NN!"JE!"NN$(KE!"NN!"DJ##LJ*"EK!"IJ:(5@!%HH!%2>*:?3%"JI&"?3!"NN%$JI*"?4)"FJ!"NN!(JE$"KJ!"GH!#IJ$"KE!"NN!!!!,!Cz!!!!!!!!
!!!!!!!!!!!!!!!!,!Bf!!!!!!Cz!!!!!!!!!!!!!!!!!!!!!!!!!!Bf!!!!!!PP%!QP!!!!!!!!!!!!!!!!!!LL!!LL!!LL!!LL;5+.'$-A@$,8!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!0"8|!!!!!!!!!!!!!!!!+"Dh!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!<"->70,5!!!!'6-*$"B--:9,!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!"?{!!!!!!!!!!!!$26+!!!!)"?h!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+6?.!#CJ:$5@%:@3!*2=!!__0!__+,A<-*<>)(BC+(>A,*<>
!!!!!!!!!!!!!!!!+(<>/"3A!!!!!!!!!!!!!!ON""ON""ON""ON""ON""ON""ON""ON""ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON
"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON
"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON"#ON!"NN!#ON!#ON!#ON!#ON!#ON!#ON!#ON!#ON!!!!+"1>+"1>!!!!+#;<+#;<
!!!!-$77-$77!!!!)#==)#==!!!!)-@3)-@3!!!!+#;<+#;<!!!!*#;>*#;>!!!!+$9=+$9=!!!!-'44-'44!!!!-#88-#88!!!!+#:=+#:=!!!!+#;>+#;>!!!!)#9;
)#9;!!!!+#9<+#9<!!!!)#6=)#6=!!!!))>7))>7!!!!+#;<+#;<!!!!)#:=)#:=!!!!-$77-$77!!!!)&=:)&=:!!!!)#==)#==!!!!+#9<+#9<!!!!+#;<+#;<!!!!
-#88-#88!!!!)#==)#==!!!!)"+-;"-@#(,8!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,",4!!!!!"Cr0"?~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!&%-?!!!!!!!!!!!!!!!!'!AN%!AN"!Jk##Ia!!Ik!#Ia+*57.*57+#?=$#>=4!IL(!JG3!JF'!JF-.32.-23B"OM!"PN,!=C%!=C+"@A"!@A*!BG!!BG/!DS
"!DS.!EC"!EC5!RM,!RM$!GF#!GF7!NQ+!NQ:!ST.!RS&$@=($@="$F:%$F:&!CJ'!EK1-14-,44!!!!3"7m3"7m3"7m!!!!&"8m&"8m&"8m(*:8*.8;.+79,,88*"<H
*"=G+"@L)"@K!!!!!!!!!!!!!"Gd!!!!!!!!!!!!'"Hd!!!!!!!!!!!!!!!!!!!!!!!!)5B.)"9,!!!!!!!!15)&!#02!!!!!!!!!!!!;$-*!!!!!!!!!!!!!!!!+-7.
!#OB!#GF!!!!!!!!!!!!!!!!&">,!!!!!!!!24*'"#LB!#ON!#G<'"?x5'6+("GP""GO.2+)!#=9!#@<!#J?!#OD&#H;3#(%/"5_-"5_%"DX!#J9!#OE&#HF(#FC+#C<
2#0,4H*%!!!!!!!!!!!!6%66"#NM!#=:!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"DXK$""0#>N!#EN!#GE!#IF!#LH!"LK!"IL!">I!#)/!!!!!!!!L%""6#8<1#==0#>;
3#;94#::4#:?,#BN!#?J04+'!#G;!#KG!#JJ!#DI!#<D!#*-!!!!!!!!'#GA!#JF##K>!#OD+#C<1#=@.#@G&#HN!#IN!#CH!$HB!#OC##C5'"GJ!#DE2&-:2&-:("@S
G(')4#:A,#BC*#DA-#;2)"@S5#9G!#EN!#:E!"99!#<8!">;!"@>!#A@!#=@!#.2!!!!L$""5#9H%#IN!#ON!#OM"#NI$#JG'#GF'#GL"#EN!%2;!!!!!!!!4,:<!#O8
6#..""JU!">`-"Ba#"I_+%CK!#BC'$ED!%G6!#OI!#JN!"BJ!";B!#*,%%ED+/3,!#OB##A6.%>6!#OD/#?:4#:>/#?E(#FK##HN!#LJ!#ND&#F6!!!!3#;?!#FM8!3u
8!3u8!3u8!3u$-J?!#HD!8##8!3u8!3uF$()/#=N!#DL!#EE!"ID"#LB%#IE'#DN!#:I8!3u8!3u$!3u$!3u7$7:3#;;3#74$!3u$!3u$!3u%$GJ))''$!3u$!3u$!3u
-!5I-!5I!!!!0#09$#;=#"D8(#B//".:0".:/*/4.)/6!!!!-&49,%6:,%7:!!!!+&4;*&6;)%7<!!!!!!!!$"Eq4"3N4",>2"7E$"):&.7<*".l)"=>!!!!!!!!$"E~
4"2E$"+>&"7E6'):2.7<)".n)"<j!!!!!!!!&"Eq8".m&"7E2.7<0")9)"==)"2M@",>!!!!!!!!&"E}("3E/%,>&.7<B")92"7E7".n)"=j!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!"C}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Lx!"M~!"9h!"Lt1"=f!!!!!!!!!!!!!!!!
!"Ev!!!!!!!!!!!!!!!!!!!!!!!!!"Bt!!!!!!!!!!!!!!!!!!!!!!!!!"@s!!!!3"<y!!!!!!!!!!!!!"Ny*"1E!!!!@"/^!!!!!!!!!!!!!"Ks!!!!!!!!!!!!!!!!
#"Cj6"9o!!!!!!!!!"L~K"$&!!!!!"Nn!">T3"<X("Gd+"1HA".I/!;G%!<F/!=J"!;I1!:>$!:>)!>D(!>B(!>C)!>B!!L{"!L{!!L{"!L{(&<:+&<:!!!!!!!!&"Gp
""K}""Kt""L}!!!!,!FG/!KJ3!MH?!CEW!)-+"5/""<d:"03""6_-!S^A!nR:!ZdF!i_9!I`;!l^%"IH!%II$$JJ!"IH!!!!="'*)"&(#"($,"1.!"4o!!!!!"0A!!!!
!"Fq!!!!)";b!"9Q!!!!!!!!!!!!'"HK)"0N!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0",t!!!!!!!!!!!!!!!!!!!!3"0/!!!!!!!!!!!!!!!!!!!!!!!!+":V!!!!
!!!!+":V3")t!!!!!!!!!!!!!!!!!!!!A"-g!!!!6"#%!!!!!!!!!".D$"Bf!"8N("7B0"5;4"69+">Y!!!!!!!!!!!!!!!!!"Cl!"CS!!!!!!!!!!!!!!!!,"Cm,"CR
!"Nd!"NU!"NU!"Nd!"Nd,+8E!"Ne!"NT!"Nm,"8a!"Nm!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("B`'"Bb/"4G."3H$"3I
:"3I""Oc!"Nc""Oc""Ob#"Nc""Ob""Oc""Ob""Ob!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NU!"NU!"NU%"Jm!"Il)"=j,"CU,"CU,$8J!"BU!"BU!!!!&"IU!"N`!"NP
!"IU!!!!!!!!/,23.,1321-./1.-0).7'!=N)!8Q(!=L4(.8.!=N.!8Q*!=L"#8B5#8B%"2?8"2?$#8:3"8:##<:0#<:'!BP'!BP&!AP&!BP+!SY6!kR<!VdG!da:!H^
M!dg5"7|!!!!5!7}!!!!5!7~!!!!!!!!!!!!!!!!"!8}!!!!#!7}!!!!#!7~!!!!!!!!!!!!!!!!!!!!,"Cj+/DJ5":u)"Dj!"5e."=h!!!!"">W!*By!!!!!"7n1!,B
3#+<0&.;+*=42!,F/,3/.,503!/C!!!!!!!!0!0@-!2T.!5b+#:s*#:s!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(!>Q!!ER!!EL!!EL
.%58+%59(!AN/*16.$?J"$@K5!9F!!9F!!!!%!CQ.#3=.#3=%!CQ%!CQ%!CQ%!CQ%!CQ%!CQ%!CQ.&3:.&3:.&3:/'18/'18/'18-%5<.%3<-%4;.%3<.&3:-%5<.&3:
.&3:.'28-%4</&1:.%3;/.24/+47/(5:/%6=/"6@!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"HD$"HD!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!&"Ib!!!!!"Mv!!!!!!!!!!!!!!!!!!!!!!!!"jL|!!!!!"Jg!!!!!!!!!!!!!!!!!!!!!!!!!!M`!"MS!!LX!!MS!!NP"!MU!!NT"!MX!!M`!!MS!!MP
!!LU.+4330+,30+,/*25,,9L"(NJ!'NL.!10%!CQ'(AL.+45.+45!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%!CQ%!CQ$%EN&%EN!!!!!!!!!!!!!!!!!!!!!!!!5"9_
!"9_!!!!!!!!*%D{!"D}+,AX",AX)*CZ"*AZ!+OL##JS!*OL#"JY'.@G%/GB$#JZ")ML!!!!!!!!!!!!!!!!!!!!!!!!)#EH!#EH*#DJ!#DJ,!7V,!7U&!Dc%!Db$!Ip
$!Ip"!Iq"!Iq(!Bv(!Bv%!Bu%!Bu'!D^'!D^#!E^#!E^!!Oe!!Oe!!Oe!!Oe'!AP'!AP%!Et%!Et%!Es%!Es#!Im#!Im#!Il#!Il*%;B*%;B4!4?'!4?)!=`)!=`7!6J
"!6J7!6Q!!7Q8!4G#!4G5!9S!!9S!"JV'"D^!"Gf#"En#"Lk'"Hg$"KV'"He#"EZ!"Gf!"Jk'"Dn!"KV#"JW!"Ji#"Jq#"LQ$"Kd!"LR!"Je""Jq$"Ki#"LV#"IX$!F_
%!F_#"Ga$"IX#"IX&"Ga#"C^&"GP#"GP*"C^#"KV)"EZ#"IQ""KV$"IQ""EZ!"IU!"IX%"Jx&"Ip!"Hp!"Ix%"JY%"IU="2^6"3X!"2^'"3X8"6a5"6W%"6W""6a:"4a
6"5_%"5_""4a!!EY!!CO+!DO)!FU!!DO!!FU+!CO*!EY!"DH!"DO*"EM*!DU"!DU+"DO+"DH!"EM!"EE!!EO)!ET)!FN"!ET*!EO*"EA!!FN!"DL""HI!"IM%"HO%"JL
*"EK!"JL#"HO!"EK&"HI+"DL&"IM%"IR!"I^%"I^!"IR!"IH!"DK!"IM%"IT%"JK*"EK!"IL!"DL""HU*"EK%"HI%"JM//85/!7R0--7,%6C+,8=/004!!!!$!Ip$!Ip
$!Ip!!!!"!Iq"!Iq"!Iq!!Mt!"Ng!!Ne!!Nm!!MZ#!MU!"Mf!!M{)):M!!!!)':O)#>S)!AU!!!!)!BU,):M!!!!,':O(#>S%!AU!!!!$!BU-%5=!!!!-"5@+!8E(!>G
(!>F*!=H(!>I(!=H+!8E-"5@2.*.(.*.<.*.+-=9-(8A%!HS$!IT!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!LT"!MO"!MN!!NN"!NN!!Li!!M>""MA#"MA!!N?!#MD""MD!%MA"!M}!"M`!!!!!!!!!!!!!!!!+'/w!!!!!!!!!!!!
!!!!!"MD"&MA!!MC#"M}!!!!!!!!!!!!3c'4.".y!!M;!"M`!!!!!!!!!!!!1".y4#'t!!!!!!!!!!!!3!.w!!!!!!!!!!!!!!!!!!!!!!!!!"Np"#MD"#MA!"NA""NV
6#8u!!!!B$+s!!!!!!!!""N|!"MD!"NX!"MnE!(v!!!!!!!!""Mp!"Nq!!M;J_#3!!!!!!!!!#MoE!(x!!!!!!!!I-%h!!!!!!!!D_):!!!!!!!!!!!!6.7z!!!!5.8f
!!!!!!!!!!!!3W,7!!!!!!!!!!!!!!!!!!!!!!!!!!Os"!Nq!!Oq!!Oq!!Or!!Or!!Ol!!M;1!-r6=%0!!!!!!!!!!!!!!!!!!Or"!Nr!!Oq3/&b/!,q!!!!!!!!!!!!
!!!!!18g!!!!.W+7!!!!!!!!!!!!!"MA!!NW!!No!!!!!!!!!!!!"3(e!!!!".7z!"MV!"No!"Nr!"Nq!!!!!!!!!!!!!!!!!!!!!#MB"!M~!!!!"f#2!!M;!#LA!"MD
!!!!!!!!!!(x!!!!!!!!!.%f!"Mp!!!!!#(v!!!!!%8u!!!!!!!!!!!!!$*r!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!LT!!!!!!!!$!HY
1"=Y!!Li!!Li!!Li!!Li!!ON"!MO"!MO!!ON"!MN"!NO!!NN!!NO"!NN"!NO!!ON!!NO!!ON6!$%!!M;5!$%!!M;36&$""A9"!GL""LU""MZ4##$!!M;!!M;)!73"!MO
""MW"#MY"#MY"#Nf6!$%!!M;(!=2"!MG""MU"#MW"#MZ""M_"#Nl!!M;-!73"!MG"#MU""M^"#Mf"#Mn"#Mk"#Nt46&$"!MO""MU""M^"#M`"#Mp""Mn""Mz"#N~,"A9
""MW"#MW"#Mg"#Mp"#Mk""Mt!!!!!!!!&!GL"#MY"#MZ"#Mn""Mn""Mt#"M}!!!!!!!!!"LU"#MY""M_"#Mk""Mz!!!!!!!!!!!!!!!!!"LZ!#Mf!#Ml!#Mt!#M~!!!!
!!!!!!!!!!!!!!M^!"Nf!"Nl!"Nt!"N~!!!!!!!!!!!!!!!!!!LO"#HN""AN!"9P"-%%!!M;!!M;!!M;!!M;!"Me"#Md"#Mc"#MU""BU"%/E!!M;!!M;!!M;!"Mh"#Md
""M`""M^"#M^"#Ge!"3J!!M;!!M;!"Mm""Mh"#Mp"#Ml"#Ml!"OY"#GY""/D!!M;!!Mu"#Mw""Mo""Mw!"Of"#M`""Mh""Bd""#&!!!!!!!!!!!!!"O~""Ml""Mh"#M_
"#M_"#8K!!!!!!!!!!!!!!!!"#M~"#Ml"#Mc""Mg"#A^!!!!!!!!!!!!!!!!!!!!""Mo"#Mf""Nj"#Hd!!!!!!!!!!!!!!!!!!!!!!!!!#Mt!#Ml!#Lf!!L^!"Mf!"Ml
!"Mt!"M~!!!!!!!!!!!!!!!!!!LM!!!!!!!!!!!!!!!!!!!!!!!!!!Mu!"Mm!!Mg!!LO""Me""Mh""Mm"!Mu!!!!!!!!!!!!!!!!%#HN"#Md"#Md""Mh"#Mw!!!!!!!!
!!!!!!!!,"AN"#Mc""M`"#Mp""Mo!!!!!!!!!!!!!!!!5"9P!#MU""M^"#Ml""Mw!"O~!!!!!!!!!!!!H-%%+"BU##M^"#Ml!"Of""Ml"#M~!!!!!!!!!!M;>%/E&#Ge
!"OY"#M`""Mh"#Ml""Mo!!!!!!M;!!M;;"3J&#GY""Mh"#M_"#Mc"#Mf"#Nt!!M;!!M;!!M;>"/D+"Bd"#M_""Mg!"Nj"#Nl!!M;!!M;!!M;!!M;J"#&5#8K,#A^%#Hd
!#Mf!!!!!!!!!!!!!!!!!!!!!!!!!!Nu!"Nm!!Mg!!!!!!!!!!!!!!!!!!!!""M{"!Mt""Mh"!Mf!!!!!!!!!!!!!!!!!!!!"#Mv"#Mq"#Ma"#La!!!!!!!!!!!!!!!!
!!!!"#Mo"#Mp""N_"#HW!!!!!!!!!!!!"#M}"#Mt"#Mj"#Mo""Ni"#BL!!!!!!!!!!!!"#Mt"#Ml"#Mg"#M_"#NX3#%%!"M{"#Mv"#Mo"#Mj"#Mg"#M`"#Mb'#;D!!!!
!!Mt"#Mq"#Mp"#Mo"#M_"#Mb&#AE!!!!!!!!!"Mh"#Ma!"N_!"Ni!#NX+#;D!!!!!!!!!!!!!!Lf!#La%#HW+#BL5#%%!!!!!!!!!!!!!!!!,!AL,!5@,!AL!!@L!!@L
!!LM!!Lk!!Li!!Li!!Lk!!!!'"Fj!!NO!!LM!!LM!!LM!!LM!!LN!!LN!!LM!!LN!!LN!!LM!!LN!!LM!!LN!!LM!!LN!!LM!!LM'2?',)78'!Oe!!Oe,)78,*79!!!!
!!Mt!!Mt!!Mt!!Mt!!Mt!!Mt!!Mt!$Mt!$Mx!!!!!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!Ne!!!!!!No!!Np!!Np!!Np!!Np!!Np!!Nn!!Nl!!Nk!!!!!!M{!!M{
!!M{!!M{!!M{!!M{!!M{!!M{!"M~!!!!#!MU#!MU#!MU#!MU#!MU#!MU#!MU#!MU#!MU!!!!!!MZ!!MZ!!MZ!!MY!!MW!!MW!!MW!!MX!!MY!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!))=?,)>>-!@j"!@j,!7_"!Kh!!LL!!LL!!LL
!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL!!LL0!@N!!@N!!!!/!060!06!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!"!AR,!AR!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!=f3!=f"!Bk,!Aj!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2!+{
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#/,'#!K=#"OJ#"KN$4&%#"C:"8>7!0B?!-DB!,EC!+DD!+CD!-?B!07>#"9C######ON##KQ&"JN##ON##ON##ON##ON
#(;1&<?3!,NC!!ON!!OP!!OQ!!OQ!!OQ!!OP!!ON!!NN!"DM!+5A#"/9!!!!!!!!!!!!!!!!!!!!"7#""8J7!$OK!!OQ!!ON!!ON!!OR!!OR!!OU!!OR!!OQ!!OQ!!ON
!!LN!#9L!6#$!!!!!!!!!!!!#(;1%8J7!"ON!!OP"!NO!!OR!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OT"!NO!!ON!!9K##/8!!!!"4&%-<>3!$OK!!OO!!NP!!OL!!ON
!!ON!!ON!!OP!!ON!!OP!!ON!!ON!!ON!!OQ!!OP!!LN!%4>#$O8-"C:#-MB!!OQ!!ON!!OQ!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OS!!ON!!CM
##8A2;:4!"OM!!ON!!OR!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OP!!ON!!ON!!OP!!ON!!OR!!MN!%49.2B=!!OP!!OQ!!OP!!OP!!OP!!OP!!OQ!!OQ!!OP!!OP
!!OP!!OQ!!OP!!OP!!OP!!OP!!OR!!ON!!>A-.CA!!OQ!!OR!!ON!!ON!!ON!!OP!!OS!!ON!!OO!!OQ!!ON!!ON!!OS!!OP!!ON!!ON!!OQ!!OL!!AA--CB!!OQ!!OR
!!ON!!ON!!ON!!OP!!OS!!ON!!ON!!OR!!OO!!ON!!OS!!OP!!ON!!ON!!OQ!!OR!!BA.-BB!!OP!!OR!!ON!!ON!!ON!!ON!!OQ!!OS!!OS!!OS!!OS!!OS!!ON!!ON
!!ON!!ON!!OP!!OR!!A>2.>A!!ON!!OR!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OQ!!ON!!ON!!OQ!!ON!!ON!!OL!!>8<14:#!MN!!OT!!ON!!OR!!ON!!ON
!!ON!!ON!!ON!!ON!!OO!!ON!!ON!!ON!!ON!!OQ!!ON!!OG4!&%-"CJ,"DM!!ON!!OT!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OP!!OR!!OP!!OR!!G;
##HA7"9C;,5@#!MN!!OO!!OQ!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!ON!!OP!!OO!!OR!!OA3!)&##@7M###N7""7#9L!!ON!!ON!!OS!!ON!!ON!!ON!!ON!!OP
!!ON!!ON!!OQ!!ON!!OR!!OC-!5,##NA!:O8!!!!A"/9M6##7!9K$!LN!!ON!!OR!!OT!!OQ!!OU!!OQ!!OP!!ON!!OQ!!OR!!O@/!4+1!.(,#6-!!!!!!!!!!!!?#1>
G0)/;$5@,!DM"!NN!!ON!!OP!!OR!!OU!!OR!!OK"!NE+!E96!%#2!.(*#=/!!!!!!!!!!!!!!!!!!!!A#/8.#BO8!8D;$5;2!>B.!BC,!DC,!DC,!D=3!;6#!MD,!C7
"#NA/#6-!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$O88#8A/#AH<%493!=@/!AA.!B@/!A<3!83(#HA/#@7!:O8!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM+"8>*"9>+"8>+"8>+"8>.";C-"=A.";B.":A-"<C!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM,"8>,"9>,"8>,"8>&";C%"=A&";B'":A&"<C!!MM!!MM!!MM!!MM!!MM!!MM!!MM#$HA!!MM!!MM
!!MM!!MM#$HA!!MM!!MM!!MM!!MM#$HA!!MM!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA!!MM!!MM!!MM!!MM!!MM!!M7!!MM!!MM!!MM!!MM!!MM!!MM!!BC!!BC
!"BC!"BC,!BC,!BC,"BC,"BC!"18,"71,!71="18!!CL!!MC+!CL!"MC!!7@7!7@,"70>"08,!70!"08!!!!!!MM!!MM!!MM#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA
#$HA#$HA!!!!!!tY!!tZ!!tZ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM&!B8&"B86"8B!"8B
+"CB!"CB!!CB+!CB!!MM!!MM!!MM&!B8&"B86"8B!"8B*"DD!"CB!!CB+!CB!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH
%!IH!!MM%!ED%"ED*!DE!!DE%!II!!HI!!IH&!HI!!MM!!MM%!ED%"ED*"DC!"DC%"IH!"IH!!IH%!IH!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"$>G"$>G"$>G@,:2
+"53!!!!/"'3/"'3/"'3"'@;3#IH!!!!"QL6"QL6"QL6-('3!!!!()@6()@6()@67';E!!!!+#+-+$+,+$+,*%.-.&96%(D811/.*(3>/*5+2)+-.%731(-y1(-.1(-.
1(-.$(I93&12#&2E.)5+)#972(4..&*15'((!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(';>+.<>*"4.
""En!"Mv!"No!"Nr!"Nv!!!!!"N^!"NJ!"NJ!"NF!"MM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NM!"Mh!"Nd!"NS!"NS!!!!!!!!
!!!!!!!!,"Cd!"6M!"8W!"An!"K{!!!!!!!!!"NJ!"NJ!"NF!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!"NS
!!!!!!!!!!!!!!!!,"Ca!"3e!!!!!!!!!"MY!"NL!"NF!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!
!!!!!!!!!!!!,"CS!!!!!!!!!!!!!"LX!"N_!"NY!"Nc!"NY!"NN!"NN!"NN!"NP!"NN!"NN!"NZ!"Nf!"Nc!"N`!"Ni!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"My
5"%&!%*L$"8p!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"&;-"BM#"LY!"Nj!!!!
!!!!!"NJ!"NJ!"NF!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NM!"Mh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!,"Cd."=Y!"Nu!!!!
!"NL!"NM!"NG!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!!!!!!!!!!!!!3"<e!!!!!!!!!!!!!"NW
!"NM!"NO!"NQ!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NO!"NO!"NT!"NT!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!L"#(3".N-"By!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("5@!!!!!!!!!!!!!!!!!!!!!!!!!"Ng!"NR!"NR!"Nb!"MN!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"MG!"NI!"NI!!!!!!!!!!!!!"Nv,"CM6"8>-"Bj#"L}!!!!!!!!!!!!!"NR!"NR!"Nb
!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"MG!"NI!"NI!!!!!!!!!!!!!"Nv,"CK."=o!!!!!!!!!"Nc!"Ne!"Nc!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NM!"MG!"NI!!!!!!!!!!!!!!!!!!!!3"<I!!!!!!!!!!!!!"Ni!"Nc!"NY!"Nb!"NY
!"NY!"NN!"NN!"NQ!"NN!"NN!"NN!"N^!"Ng!"N`!"Ne!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"Bb!!!!3".K-"Bp*"E|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!:"5x!"$<!"8p!"A}!!!!!!!!!!!!!"NR!"NR!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NM!"MG!"NI!"NI!!!!!!!!!!!!!"No,"CM!"3o!!!!!!!!!"N^!"NR!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NM!"MG!"NI!!!!!!!!!!!!!!!!!"Nt,"CN!!!!!!!!!!!!!"Nm!"NP!"NQ!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NP
!"NO!"NP!"NN!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mu5"%'!")M!";s!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!#":w2"5/*"En""Mv!"Nm!"Np!"Mv!!!!!"N^!"NJ!"NJ!"MF!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN
!"NN!"MM!"Nh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!!"Be!"8L!"AM!"KY!"Nk!!!!!!!!!"NJ!"NJ!"NF!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM
!"NN!"NN!"NN!"NM!"Nh!"Nd!"NS!"NS!!!!!!!!!!!!!!!!!"Bd$"=Y!"Mu!!!!!"NL!"NM!"NG!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN
!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!!!!!!!!!!!!!!";e!!!!!!!!!!!!!"NW!"NM!"NO!"NQ!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NO!"NO!"NT!"NT
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""(.".N!"Ay!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!J"%<6"9W-"Bn#"K{!!!!!!!!!"NJ!"NJ!"MF!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"MN!"Nh!"Nd!"NS!"NS
!!!!!!!!!!!!!!!!!"Ba;"4f!!!!!!!!!"NY!"NL!"NF!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!
!!!!!!!!!!!!!"BS!!!!!!!!!!!!""MX!"N_!"NY!"Na!"NY!"NN!"NN!"NN!"NP!"NN!"NN!"NZ!"N^!"Nc!"N`!"Ni!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ny
5"%&E"*O3"8p!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"4@!!!!!!!!!!!!!!!!
!!!!!!!!!"Ng!"NR!"NR!"Mb!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"MN!"MM!"NG!"NI!"NI!!!!!!!!!!!!!"Nu!"BL8"7?
6"9p-"B}!!!!!!!!!!!!!"NR!"NR!"Mc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"MN!"MM!"NG!"NI!"NI!!!!!!!!!!!!!"No
!"BM;"4p!!!!!!!!!"N^!"NR!"Nc!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"NG!"NI!!!!!!!!!!!!!!!!!"Nt!"BN
!!!!!!!!!!!!!"Nm!"NP!"NQ!"NQ!"NR!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NP!"NO!"NP!"NN!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nu5"%'D"+M3"<s!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2":w3"&<!"Aj!"K}!!!!!!!!!!!!!"NR!"NR!"Nb
!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"NG!"NI!"NI!!!!!!!!!!!!!"Nt!"BJ$"=o!!!!!!!!!"Nc!"Ne!"Nc!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"MM!"NG!"NI!!!!!!!!!!!!!!!!!!!!!";I!!!!!!!!!!!!!"Ni!"Nc!"NY!"Nb!"NY
!"NY!"NN!"NN!"NQ!"NN!"NN!"NN!"N^!"Nd!"N`!"Ne!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Bb!!!!.".K!"Ap!#D{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"4w!"LJ+":>3"8>3";F6"8B*":?""KT<"()*"'&>"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!
1"23!"MO!"NO$"KL!":;!"JL3"<<!";=!"IL3";=$"JL!":<!"JM4":<#"KM1"3=1"<=;"2>,"0D!"=?,"23!"14!"MN,"BB!"BC/"?A<"25/"45+";F."8C+"9?7"5=
$"@k7"5>#"Ak""LR!"LQ!"LQ*":J6"8>3";F3"9B*":J""JT*"((>"&'>"&(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NN!"MN!"JL4";;$"KL!":=3";=$"JJ!":;
!"IL4":<#"KM!":<!"JM;"2<1"<=1"3>,"0D!"=?!"13,"23!"MO!"BC,"BC/"?@/"44;"35+";F+"8C-"9?6"5:#"@M7"5:#"AN""LI!"MI!"MJ+":?!"8B!";F#"9?
+":>#"JS="((+"&'+"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"MO!"NO$"KK!":<!"JL4";<!";=!"JL4";=%"JL!":<!"KM4";<$"KM""2=""<=+"3<3"0D1"=?
="141"23!"MM,"BC!"BB!"?A,"44!"35)";F,"8>)"9B$"5?,"@k#"5>+"Ak!"LQ""KQ""LP*":J$"8B!";F!"8?+":J""KS+"((>"''+"&'!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"MN!"MN!"JK4";<$"KL!";<3"<=%"JL!";;!"JL4";<$"KM!":<!"KM+"3=""<=""2=3"0D1"=?1"23="13!"MO!"BC,"BC!"?@!"25,"44)";F)"8>
+"9B#"5:+"@M#"5:+"AM!"LH""LI>".5!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"&,!"NO!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#Nf/"+H!!!!!!!!
!!!!!#)G4"94:"5T!!!!!!!!!!!!!!!!!!!!!!!!!!!!0"4W9",<,"3J!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"-Y!!!!!!!!!!!!!!!!!!!!0"&@!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!="03!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"(F!!!!!!!!!!!!.",J9"+B0"3S!!!!!!!!!!!!!!!!!!!!!!!!
!!!!:"5V3":<!"+Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"6e!!!!!!!!!!!!!!!!!!!!9"&/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""03!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!F")I!!!!!!!!!!!!5",J+"+6,"3V!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"4Y"":9C"+E!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!/"6b!!!!!!!!!!!!!!!!!!!!#".6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!8"&@!!!!/"=z!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"N~5"+H
!!!!!!!!!!!!E"*J""96!"4V!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"4Z*",G0"3O!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!A"-o!!!!!!!!!!!!!!!!!!!!*"4.
""En!"Mv!"Np!"Nr!"Nw!!!!!"NZ!"NJ!"NJ!"NF!"NM!"MM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NK!"NU!"NN!"Ni!"Nd!"NS!"NS!!!!!!!!
!!!!!!!!,"Cd!"6M!"8W!"Ao!"K{!!!!!!!!!"NJ!"NJ!"NF!"MM!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NV!"NN!"Ni!"Nd!"NS!"NS
!!!!!!!!!!!!!!!!,"Ca!"3g!!!!!!!!!"MW!"MO!"NF!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"Nh!"Nd!"NS!!!!!!!!
!!!!!!!!!!!!,"CT!!!!!!!!!!!!!"MY!"N`!"NY!"Ne!"NY!"NN!"NN!"NN!"NP!"NN!"NJ!"NV!"Nd!"Nc!"Na!"Nj!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"My
5"%&!%*L!";x!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"&<-"BM#"LY!"Nl!!!!
!!!!!"NJ!"NJ!"NF!"NM!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"Ni!"Nd!"NS!"NS!!!!!!!!!!!!!!!!,"Cd."=Y!"Nv!!!!
!"NK!"NL!"NG!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"Ni!"Nd!"NS!!!!!!!!!!!!!!!!!!!!3"<e!!!!!!!!!!!!!"NX
!"NM!"NO!"NZ!"N_!"NQ!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!!!!!"NT!"NU!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!L"#(3"/N-"Bz!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("5?!!!!!!!!!!!!!!!!!!!!!!!!!"Ng!"NR!"NR!"Nc!"NN!"NN
!"NN!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NV!"NM!"NN!"NN!"MF!"NJ!"NI!!!!!!!!!!!!!"Nw,"CM6"8>-"Bj#"L~!!!!!!!!!!!!!"NR!"NR!"Nc
!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NW!"NO!"NO!"NN!"MF!"NJ!"NI!!!!!!!!!!!!!"Nw,"CJ."=p!!!!!!!!!"Ni!"NE!"Nc!"NN
!"NN!"NM!"MN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NM!"MF!"NJ!!!!!!!!!!!!!!!!!!!!3"<J!!!!!!!!!!!!!"Ni!"Nc!"NY!"Mc!"NZ
!"NZ!"NN!"NN!"NR!"NN!"NN!"NK!"NZ!"Ng!"N`!"Nf!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"CdL"""3".L-"Bq*"E}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!:"5y!"$<!"8p!"A~!!!!!!!!!!!!!"NR!"NR!"Nc!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"NN!"NM!"MF!"NJ!"MI!!!!!!!!!!!!!"Np,"CM!"3p!!!!!!!!!"N^!"NR!"Nc!"NN!"NN!"NO!"NO!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"NM!"MF!"MJ!!!!!!!!!!!!!!!!!"Nu,"CN!!!!!!!!!!!!!"Nm!"NP!"NZ!"N_!"MQ!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO
!"NO!"Nu!"NO!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mv5"%'!"*N!";t!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!#":x2"5.*"En""Mv!"Nn!"Mp!"Nw!!!!!"N^!"NJ!"NJ!"NF!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NL
!"NV!"NN!"Ni!"Ne!"NR!"NS!!!!!!!!!!!!!!!!!"Be!"8L!"AM!"KZ!"Nk!!!!!!!!!"NJ!"NM!"NG!"NN!"NN!"MN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NK!"NM!"NM!"Ni!"Ne!"NR!"NS!!!!!!!!!!!!!!!!!"Bd$"=Z!"Mv!!!!!"NT!"Ng!"NG!"NN!"MN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN
!"NN!"NN!"NM!"Ni!"Ne!"NR!!!!!!!!!!!!!!!!!!!!!";e!!!!!!!!!!!!!"NX!"NN!"NN!"NP!"NP!"NQ!"NN!"NN!"NN!"NN!"NN!"NZ!"NZ!"NO!"NO!"NU!"NU
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""(.".O!"Az!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!J"%<6"9W-"An#"L|!!!!!!!!!"NJ!"NJ!"NF!"NN!"NN!"NN!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NQ!"NN!"Ni!"Ne!"NR!"NS
!!!!!!!!!!!!!!!!!"Bb;"4g!!!!!!!!!"NY!"NM!"NG!"NN!"NN!"MM!"NM!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NM!"Ni!"Ne!"NR!!!!!!!!
!!!!!!!!!!!!!"BS!!!!!!!!!!!!""MX!"N_!"NV!"NK!"N_!"NN!"NN!"NN!"NQ!"NN!"NN!"N^!"N_!"Nc!"Nz!"Nj!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nz
5"%&D"+L3"<y!!!!!!!!!!!!&"I}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"4@!!!!!!!!!!!!!!!!
!!!!!!!!!"Ng!"NR!"NR!"Nc!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NW!"NO!"NN!"MN!"NF!"NJ!"NI!!!!!!!!!!!!!"Nw!"BM8"7?
6"9p-"B~!!!!!!!!!!!!!"NU!"NR!"Nc!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NL!"NN!"MM!"NF!"NJ!"NI!!!!!!!!!!!!!"Np
!"BM;"4q!!!!!!!!!"Nu!"N_!"Nc!"NN!"NN!"MO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"MM!"NF!"MJ!!!!!!!!!!!!!!!!!"Nu!"BN
!!!!!!!!!!!!!"Nm!"NP!"MQ!"NP!"NQ!"NN!"NN!"NN!"NN!"NN!"NY!"NZ!"NO!"NO!"NP!"NO!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nv5"%'D"+N3"<t!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2":x3"&<!"Aj!"K~!!!!!!!!!!!!!"NR!"NR!"Nc
!"NN!"NN!"NN!"NO!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NU!"NO!"NO!"MN!"NF!"MJ!"NI!!!!!!!!!!!!!"Nv!"BJ$"=p!!!!!!!!!"Nc!"Nf!"Nc!"NN
!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NN!"NO!"MM!"MF!"NJ!!!!!!!!!!!!!!!!!!!!!";J!!!!!!!!!!!!!"Ni!"Nc!"NY!"MU!"NT
!"NZ!"NN!"NN!"NR!"NN!"NN!"NN!"N^!"Nd!"Nm!"Nf!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$Bb!"""-"/L!"Aq!#D|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"4x!"LJ+":?3"8>3";F6"8B*":?""KU<"()*"'&>"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!"MO!"NO$"KM!":<!"JK3"<<!";=!"IL3";=$"JL!":<!"JM4":<#"KM1"3=1"<=;"2>,"0E!"=?,"23!"14!"NN,"CB!"BD/"@B<"35/"45+";F."8D+"9?7"5>
$"@k7"5>#"Ak!"LR!"MQ!"MQ*":J6"8?3";F3"9B*":K""JT*"((>"&'>"&(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NN!"MN!"JL4";;$"KL!":=3";=$"JI!"::
!"IL4":<#"KM!":<!"JM;"2=1"<=1"3>,"0D!"=?!"13,"23!"NO!"BC,"CD/"@?/"43;"45+";F+"8D-"9?6"5:#"@M7"5:#"AN!"LH!"MI!"MJ+":?!"8B!";F#"9?
+":>#"JS="((+"&'+"&'!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"MO!"NO$"KL!":=!"JL4";<!";=!"JL4";=%"JL!":<!"KM4";<$"KM""2=""<=+"3<3"0E1">?
="241"23!"NN,"CD!"BC!"?B,"45!"36)";G,"8>)"9C$"5?,"@k#"6>+"Ak""KR""LQ""LP*":J$"8B!";F!"8?+":J""KS+"((>"''+"&'!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"MN!"MN!"JK4";<$"KM!";<3"<=%"JK!"::!"JK4";<$"KM!":<!"KL+"3=""<=""2=3"0D1">?1"23="24!"NO!"BD,"CD!"??!"25,"44)";G)"8>
+"9C#"5:+"@M#"5:+"AN""LH!"MI>".5!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"&,!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"+H!!!!!!!!
!!!!!"&04"94:"5U!!!!!!!!!!!!!!!!!!!!!!!!!!!!0"4W9",<,"3J!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"-Y!!!!!!!!!!!!!!!!!!!!0"&@!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!="03!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"(F!!!!!!!!!!!!/"*G9"+B0"3U!!!!!!!!!!!!!!!!!!!!!!!!
!!!!:"5W3":<!"+Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"6e!!!!!!!!!!!!!!!!!!!!9"&/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""03!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!F")F!!!!!!!!!!!!6"*G+"+6,"3V!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"4Z"":9C"+E!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!/"6b!!!!!!!!!!!!!!!!!!!!#".6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!8"&@!!!!/"=z!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5"+H
!!!!!!!!!!!!G"(9""96!"4V!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"4Z*",G0"3O!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!A"-o!!!!!!!!!!!!!!!!!!!!#!Ee
"!Ff"!Ff$!Ff$!Ff"!Ff"!Gg"!Ff"!Fg"!Fg!!Gf"!Ff"!Ff"!Ff!!Gg"!Fe"!Fg"!Ff"!Ff"!Fg#!Ef"!Ff"!Ff$!Ff$!Ff$!Ff#!Hg(!Fe(!Ef(!Ff)!Ff)!Ff(!Ff
'!Gg(!Ff'!Gf'!Gf(!Fg(!Ff(!Ff(!Ff(!Ff(!Fe(!Ff(!Ff(!Ff(!Ff(!Fe(!Ff(!Ff)!Gf)!Ff(!Gf(!Gg!!!!!!!!!!qx'!py!!WX/!WY'"?H)"?>""MU!"Mt!"KT
!"6Y!"6K'"?>)"?H!"Mt!"LU8"7Y#"KT8"6K!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!""56:e5#:h!!!!'#;>'#;>!!!!-#;>-#;>!!!!'!;@'!;@!!!!-!;@
-!;@!!!!'#;>'#;>!!!!-#;>-#;>!!!!%!?B%!?B!!!!+!?B+!?B!!!!%!?C%!?C!!!!+!?C+!?C!!!!$!@B$!@B!!!!+!@B+!@B!!!!!!!!!!!!!!!!!!!!!!!!+'75
+'75+'750!,33!,33!,36!,3$"Hq"#Zx!#Zx!!!!!!!!(#>L(">M""KJ/"33-"331!66(!66)!=@)!=@)!=?)!=?-!9;)!9;*!<=)!<=(!>@)!>@)!=?)!=?!!!!!!!!
!!!!!!!!!"So)"So!!!!!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md!!MQ!!Md
!!MQ!!Md!!MQ!!Md!!MQ!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc!!MR!!Mc
!!MR!!Mc!!MR!!Mc!!MR!!!!)"=S)"=S)"=S)"=S)"=S)"=S)"=S++98,+4709/F!!!!0,/S0#/_0"/`09/F09/F!!!!0,/S0#/_0"/`09/F,#<n'#<n*"?j&"?jJ5)+
!!!!=36-7)G:6%OB>"HL9#MU2%TS23VB2-VL9.OLG8,-!!!!2%RF>#HN4(QK2%RF>#HN8%KO6)QE3+IF8(IL8)IL8'IO:)GN1&+I!!!!1&+I1&.I1&*I1&*I1&*I2)*F
!!!!2)*F2)-F2)(F2)(F2)(F!!!!5(#15$#,5"##!!!!!!!!0AY7(4kM%,qY%(ub$%xj$"vo$&vl$/vd43fP44fP49BB!!!!71KQ,&dj*%gl)$jn($lr(%lr!!!!7.KK
4+PQ1(WW0'YY/&^Z-$bb,#dd2+XW!!!!E*/iD%1WC%3JC$3@C"3@B15%$$GE$$GE,!Bz!!Bz*!Dz!!Dz*'9?+':>*'9?+':>*'9?+':>*'9?+':>*'9?+':>*'9?+':>
*'9?+':>*'9?+':>,!Bz!!Bz*'9?+':>(%FL!%FL!'Si!'Si!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"5D)"5D1"5D)"5D!!!!!!!!!+Vb!+Vb!!!!!!!!0"-23"-2
3",26",2&#BC'#BC""Kl"#Ll!!Pg"!Pg!!Pg"!Pg!!Pg"!Pg"!KI!!JL!$MJ$!JL!!!!!!!!!!!!!!!!A$-T5"9<7",_!$-T!"9<,",_A$-T5"9<7",_!$-T!"9<,",_
A$-T5"9<7",_!$-T!"9<,",_%!EH%!EH+!99+!99)!=<0"01&"Cc+#;R$!Gr$!Gr%1V~@1V~!!!!2$*:1#,<1#+=2"+?2",@2#+@1#,A%#EF%#EF+!99+!99%"EG%"EG
+!99+!99)#<>*#<>.%31.%31)#<>*#<>.$32.$32)!<@*!<@."34."34,$750#00,$750#002%,+0#0-2%,+0#0-.#34.#34.#34.#34*%<8*%<8*%<8*&<7*!;F*!;F
1$-@&#C84#'&-"5+'&@6""Je!!!!0".90".90".9!!!!-&4<-&4<-)49!!!!,-48,-48,144!!!!-*4<-*4<--49!!!!-(6@-(6@-+6=!!!!1(-:1(-:1+-7!!!!1(-<
1(-<1+-9!!!!0&/A0&/A0)/>!!!!1)->1)->1,-;!!!!6*,46*,46*,4!!!!-*,4-*,4-*,4*'9?*(9>*'9?*(9>!!!!#"KT#"KT-"5I-"5I+"7I-"7I!!!!!!!!8#3}
$#3}!!NO!!NQ!!AK)"EA)!FF3!<F!!NO!!NQ.!AK""EA!!FF!!<F)#OS!#PS!!!!0".90".90".9/"25,#LR!#LR0#34,#34$#H=!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-";l-"6P!!!!B"-X-"1E!"Nn!!!!D"+G!!!!!"Fd!"Nq7"(i!!!!1">y,"B~!!!!!!!!
!!!!!"*I!"NN!!!!0&1G!"Nw!"Nv!"NN&"5H!"NN!!!!>"1J!"NN!"N~!"NN!"=d!"NN!!!!4";f!"NN!!!!!"NN!">{!"NN!!!!!!!!!"NN!"NP!"NN!!!!!"NN!"N^
!!!!!"NN!"NN!"NN!!!!!"NN!"NN,"C{!"NN!"NN!"NN!"F{!"NN!"NP)"Fn!"NN!"NN!"NN!!!!!"NN!"N^("Gv!"NN!"NN!"NN!!!!!"NN!"N^("Gu!"NN!"NP!"NN
!!!!!"NN!"N^)"Ft!"NN!"NP!"NN!">}!"NN!"NR+"Dk!"NP!"NS!"NN!"<w!"NN!"Nh0"?l!"NN!"NZ!"NN!!!!!"NN!"Nq!!!!!"NN!!!!!"NQ!!!!!"NT!"N~!!!!
!"NQ!!!!!"Nr#"=S!"Nq!!!!2":G!"No!!!!!!!!%"*,!!!!!!!!."%%!!!!!!!!!"Nz2"')!"Na!!!!I"##!!!!!!!!!!!!!!!!!!!!!!!!""/K!"Bc7"-I!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"=J/"8I=".9!!!!!!!!!!!!!!!!!!!!!"F:%"F6/"6.!!!!!!!!!!!!!!!!5"-;!!!!B"-:!!!!!!!!
!!!!!!!!!!!!1"37!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2"=v5":vC",=2"=m!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!-":xB"-W!!!!-"6WD"+H!!!!!!!!."0G!!!!!!!!!!!!!!!!!"MW!!!!!!!!!!!!!!!!!!!!0"1I!"NN!!!!!"*O!"Nk!!!!!"NN="2S!"NN!!!!'"4S
!"NN!!!!!"NN!!!!!"NN!!!!!!!!!"NN!"N~!"NN1">v!"NN!"Nm!"=u!"NN!"NN!"NN!!!!!"NN!"N^!"Bz!"NN!"NN!"NN!!!!!"NN!"N^!"Ew!"NN!"NN!"NN!!!!
!"NN!"NN!"Fv!"NN!"NN!"NN("G{!"NN!"NN!"Fm!"NN!"NP!"NN!!!!!"NN!"N^!"Ew!"NN!"NN!"NN!!!!!"NN!"N^!"Cw!"NN!"NM!"NN!!!!!"NN!"N^!">x!"NN
!"NO!"NN0"?v!"NN!"NR!"<p!"NP!"Nh!"NN!!!!!"NN!"Nm!!!!!"NN!!!!!"NW!!!!!"Ng!!!!!!!!!"Ng!!!!!!!!1";C!!!!!!!!#"=4!!!!$"K~!"N|."%1!"Nl
!!!!%"*&!"N|!"Nt!"NyH"$.!"NV!!!!2"((!!!!!!!!!!!!!!!!!!!!!!!!5".I""B`!"-G!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!"FH%"F=/"63!!!!!!!!!!!!!!!!!!!!&"=E/"8F=".5!!!!!!!!!!!!!!!!C",9!!!!1"39!!!!!!!!!!!!!!!!!!!!B"->!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!2"=t2"=r5"->5":n!!!!!"=f!"=N!!!!2"=f2"=N!!!!!"Of!"OO!!!!!!!!!"<v!!!!!!!!!!!!2"<v2"+z2"+Q21+=4"(v4%'I!"Ob!"Nb!"OC!"NC!"Nc!"MN
!"MN!"NC!!!!!!!!2"=f!"=f!"Ne!"Od!"Od!"OT!"OT!"Od!"OT!"OT!"OT2"=N!"=N!"OZ("GT!"GT!"OM#!II(#??(#??-%99.%60)&<;)&<;)&<;'!@@!!!!!!!!
&$A>*%<9-%86##E@2$43*#>;.):4/(054+(,)'>5*&?2+"<C0#250$56!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!'";v,"6X!!!!!",V1"1G!!!!!!!!!"*E!!!!
!!!!!!!!!!!!!"Nn!!!!!!!!!!!!!!!!!"NjD"*O!"NN!!!!."1I!!!!!!!!!"NN4"5T!"NN!!!!!"0P!"NN!!!!!"NN!!!!!"NN!!!!!!!!!"NN!"Nl!"NN0"?t!"NN
!!!!!"<v!"NN!"N^!"NN,"Cz!"NN!"NN!!!!!"NN!"N^!"NN)"Fw!"NN!"NN!!!!!"NN!"NN!"NN("Gv!"NN!"NN!!!!!"NN!"NN!"NN("Gm!"NN!"NN!"F{!"NN!"N^
!"NN)"Fv!"NN!"NP!!!!!"NN!"N^!"NN+"Dw!"NN!"NN!!!!!"NN!"N^!"NN0"?w!"NN!"NM!!!!!"NN!"NR!"NP2"=p!"NN!"NO!">u!"NN!"Nm!"NN!!!!!"NN!"Ni
!!!!!"NN!!!!!"Ng!!!!!"Ng!!!!!!!!!"NW!!!!!!!!/"=4!!!!!!!!#";C!!!!!!!!!"N|@"*&!"Nm!"J~<"%1!"N|#"L{!"N{5"((!"NV!!!!#"$.!"Ny!!!!!!!!
!!!!!!!!!!!!>"/J,"B`+"-F!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"=E("8F$".5!!!!!!!!!!!!!!!!!!!!("GH$"F=*"63!!!!
!!!!!!!!!!!!-"->!!!!!",>!!!!!!!!!!!!!!!!!!!!+"39!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"<t!"9n!"+9!"<r!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(":l!",V!!!!,"6O!"*F!!!!!!!!1"0E!"Nn!"=y!!!!!"B~!!!!("Gd0"(i!"Nq!!!!!"Nw.&1G!"NN!!!!
D"*I!!!!!!!!!"NN!"1K!"NN!"Nv4"4G!"NN!!!!!"NN!"9f!"NN!"M~2"=d!"NN!!!!!"NN!!!!!"NN!!!!0"?{!"NN!"N^!"NN!!!!!"NN!"NP!!!!!"NN!"NN!"NN
!"Bz!"NN!"NN!!!!!"NN!"NP!"NN!"En!"NN!"NN("G{!"NN!"N^!"NN!"Fv!"NN!"NN!!!!!"NN!"N^!"NN!"Fu!"NN!"NN!!!!!"NN!"N^!"NN!"Es!"NN!"NP!!!!
!"NN!"NR!"NP!"Cl!"NN!"NP0"?}!"NN!"Nh!"NN!#>j!"NN!"NS2"=w!"NN!"Nq!"NN!!!!!"NN!"NZ!!!!!"NN!"N}!"NQ!!!!!"NT!!!!!!!!!"NQ!!!!!"Mn#":G
!"Mp!!!!/"=S!"Nr!!!!!!!!<"%%!!!!!!!!@"*,!!!!!!!!!"N|#"##!"Na!!!!6"')!!!!!!!!!!!!!!!!!!!!!!!!!!!!,".L+"BbA"-I!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("G:$"F6*"6.!!!!!!!!!!!!!!!!!!!!,"=J("8I$".9!!!!!!!!!!!!!!!!!"+=!!!!+"37!!!!!!!!!!!!!!!!!!!!!",:
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"<v!"<m-"-;!"9v!!!!!!!!!!!!!!!!!!!!!!!!-";l-"6O!!!!B"-X-"1E!"Nn!!!!D"+G!!!!!"Fe!"Nq7"(j!!!!
1">r,"C~!!!!!!!!!!!!!"*J!!!!!!!!0&1G!!!!!"Nt!"N{&"4B!"N}!!!!>"1J!!!!!"N~!!!!!"=Y!!!!!!!!4";e!!!!!!!!!!!!!">{!!!!!!!!!!!!!!!!!!!!
!!!!!"Bs!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"F{!!!!!!!!)"Fu!!!!!!!!!!!!!!!!!!!!!!!!("Gx!!!!!!!!!!!!!!!!!!!!!!!!
("Gt!!!!!!!!!!!!!!!!!!!!!!!!)"Fy!!!!!!!!!!!!!">}!!!!!!!!+"Dp!!!!!"N~!!!!!"<k!!!!!!!!0"?p!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!4"9{!!!!!!!!!"Nr#">T!"Nq!!!!2":G!"No!!!!!!!!%"*,!!!!!!!!."&%!!!!!!!!!"Nz2"')!"Na!!!!I"#$!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!#"@I."8K<"0:!!!!!!!!!!!!!!!!!!!!!"E;%"G7."70!!!!!!!!!!!!!!!!!!!!!!!!:"56!!!!!!!!!!!!!!!!!!!!1"37!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!/";|3"<s5":rE"*:2"=g5",7!!!!!!!!!!!!!!!!!!!!!!!!!"Bc""/K7"-I!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-":xB"-W!!!!-"6W
D"+H!!!!!!!!."0G!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"2I!!!!!!!!!"*N!!!!!!!!!!!!="2V!!!!!!!!'"4R!!!!!"Nw!"Nr5":n!"Nr!!!!!!!!
!!!!!!!!!!!!1">v!!!!!!!!!"=u!!!!!!!!!!!!!!!!!!!!!!!!!"B~!!!!!!!!!!!!,"Cy!!!!!!!!!"E~!!!!!!!!!!!!!!!!!!!!!!!!!"F~!!!!!!!!!!!!("G{
!!!!!!!!!"Fu!!!!!!!!!!!!!!!!!!!!!!!!!"E|!!!!!!!!!!!!!!!!!!!!!!!!!"Ct!!!!!!!!!!!!!!!!!!!!!!!!!">z!!!!!!!!!!!!0"?v!!!!!!!!!"<r!!!!
!"L|!!!!2"={!!!!!!!!!!!!!!!!!!!!!"N~!!!!!!!!!!!!!!!!!!!!!!!!!!!!1";C!!!!!!!!#"=3!!!!$"K}!"N|."%1!"Nl!!!!%")&!"N|!"Nu!"NyH"$.!"NV
!!!!2"'(!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"ED%"G>."74!!!!!!!!!!!!!!!!!!!!%">J."8H<"08!!!!!!!!!!!!!!!!!!!!!!!!1";5!!!!
!!!!!!!!!!!!!!!!B"->!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!<"3y3"<p2"=p5",:5":gE"*6!!!!!!!!!!!!!!!!!!!!!!!!""B`5".I!!!!!"-G!!!!!!!!!!!!
!!!!!!!!!!!!'";v,"6X!!!!!",V1"1G!!!!!!!!!"*D!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!D"*O!!!!!!!!."1I!!!!!!!!!!!!5"4V!!!!!!!!!"0O
!!!!!!!!!"No1">o!"Nr!!!!!!!!!"Nv!!!!!!!!0"?t!!!!!!!!!"<v!!!!!!!!!!!!,"C~!!!!!!!!!!!!!!!!!!!!!!!!)"Fq!!!!!!!!!!!!!!!!!!!!!!!!("G|
!!!!!!!!!!!!!!!!!!!!!!!!("Gu!!!!!!!!!"F{!!!!!!!!!!!!)"F~!!!!!!!!!!!!!!!!!!!!!!!!+"D}!!!!!!!!!"Ez!!!!!!!!!!!!0"?{!!!!!!!!!!!!!!!!
!!!!!!!!2"=s!!!!!!!!!">u!!!!!!!!!"Nw4";z!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"N~!!!!!!!!.">4!!!!!!!!#":B!!!!!!!!!"N|@"*&!"Nm
!"I~;"&2!"N|#"L{!"N{5"((!"NV!!!!#"#-!"Ny!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"@E)"8H.",9!!!!!!!!!!!!!!!!!!!!)"FH#"G>*"74
!!!!!!!!!!!!!!!!!!!!!!!!!"4K!!!!!!!!!!!!!!!!!!!!+"39!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%";v!";p!"9g!")6!"<n#"08!!!!!!!!!!!!!!!!!!!!
!!!!,"B`>"/J!!!!+"-F!!!!!!!!!!!!!!!!!!!!!!!!(":l!",V!!!!,"6O!"*F!!!!!!!!1"0E!"Nn!"=y!!!!!"B~!!!!("Ge0"(h!"Nq!!!!!!!!.&2G!!!!!!!!
D"*H!!!!!!!!!"N{!"1D!"N{!"Nv4"4G!"N}!!!!!!!!!"8`!!!!!"M~2"=e!!!!!!!!!!!!!!!!!!!!!!!!0"?{!!!!!!!!!!!!!">u!!!!!!!!!!!!!!!!!!!!!!!!
!"B|!!!!!!!!!!!!!!!!!!!!!!!!!"Eu!!!!!!!!("G{!!!!!!!!!!!!!"F~!!!!!!!!("G|!!!!!!!!!!!!!"F}!!!!!!!!)"F}!!!!!!!!!!!!!"E{!!!!!!!!!!!!
!!!!!!!!!!!!!"Cq!!!!!!!!0"?}!!!!!"Ny!"N~!"9d!!!!!!!!2"=w!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mn#";H
!"Mp!!!!/"=S!"Nr!!!!!!!!<"%%!!!!!!!!@"*,!!!!!!!!!"N|!!!!!"Na!!!!!!!!!!!!!!!!!!!!!!!!#"$#6"')!!!!!!!!!!!!!!!!!!!!!!!!)"FE#"H7*"61
!!!!!!!!!!!!!!!!!!!!,">I)"8K#"0;!!!!!!!!!!!!!!!!!!!!!!!!#";D!!!!!!!!!!!!!!!!!!!!!",:!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"2v!";s!"<g
.",7!"9q!")7!!!!!!!!!!!!!!!!!!!!!!!!!!!!A"-I,".L+"Bb!!!!!!!!!!!!!!!!!!!!!!!!("Gy-"6N!!!!B"-K."0D!"Nn!"N~D"+E!!!!!"FP!"Lf:"%<!!!!
1">_,"B~!!!!!!!!!!!!#%&9!!!!!!!!0&1G!!!!!"No!"N}&"46!"N}!!!!="2K!!!!!!!!!!!!!"=X!!!!!!!!4";g!!!!!!!!!!!!!">{!!!!!!!!1">~!!!!!!!!
!!!!!"Bs!!!!!!!!0"?w!!!!!!!!!!!!!!!!!!!!!!!!,"C}!!!!!!!!!!!!!"F{!!!!!!!!)"Fu!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
("Gt!!!!!!!!!!!!!!!!!!!!!!!!)"Fy!!!!!!!!!!!!!">}!!!!!!!!+"Dq!!!!!"N~!!!!!"<k!!!!!!!!0"?p!!!!!!!!!!!!!"9h!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!"Nr#"=S!"Nq!!!!2":G!"No!!!!!!!!%"*,!!!!!!!!."%%!!!!!!!!!"Nz2"')!"Na'"H_!!!!!"Nx!!!!!!!!!!!!)"7G0"5H!!!!
!!!!!!!!!!!!!!!!!!!!#"@I/"8I<"/9!!!!!!!!!!!!!!!!!!!!!"F:&"E6/"5.!!!!!!!!!!!!!!!!!!!!!!!!:"56!!!!!!!!!!!!!!!!!!!!7N#&!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!/"2=2"=v5":vC",?2"=m5"-:!!!!!!!!!!!!!!!!!!!!!!!!!!!!""/K!"Bc7"-I!!!!!!!!!!!!!!!!!!!!!!!!1"4kB"-T!!!!-"6LD"+C
!!!!!!!!-"1G!!!!1";q!!!!4"8C!!!!!!!!!!!!!!!!!!!!!!!!0"/7!!!!!"L}!"*O!!!!!!!!!!!!="2F!!!!!!!!'"4U!!!!!"Nw!"Nr5":o!"Nr!!!!!!!!!!!!
!!!!!!!!1">v!!!!!!!!!"=t!!!!!!!!!!!!!!!!!!!!!!!!!"B}!!!!!!!!!!!!,"Cy!!!!!!!!!"Eu!!!!!!!!!!!!!!!!!!!!!!!!!"F}!!!!!!!!!!!!("G{!!!!
!!!!!"Fu!!!!!!!!!!!!!!!!!!!!!!!!!"E}!!!!!!!!!!!!!!!!!!!!!!!!!"Ct!!!!!!!!!!!!!!!!!!!!!!!!!">y!!!!!!!!!!!!0"?u!!!!!!!!!"<t!!!!!"M|
!!!!2"=^!!!!!!!!!!!!!!!!!!!!!"N~5"8t!!!!!!!!!!!!!!!!!!!!!!!!1";C!!!!!!!!#"=4!!!!$"K~!"N|."%1!"Nl!"Gw%"*&!"N|'"Ht!"NyH"$.!"NV!"EX
!!!!!"M{!!!!!!!!!!!!!"5=!"?~!!!!!!!!!!!!!!!!!!!!!!!!!"FE%"F=/"63!!!!!!!!!!!!!!!!!!!!&"?E/"8E5":m!!!!!!!!!!!!!!!!!!!!!!!!1";5!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!D"+72"=t2"=r5".>D"+:=".5!!!!!!!!!!!!!!!!!!!!!!!!!!!!""B`5".I!"-G!!!!!!!!!!!!
!!!!!!!!!!!!*"5j,"6W!!!!!",I1"1F!!!!!!!!!"*E!!!!("Gh!!!!0"%S!!!!!!!!!!!!!!!!!!!!!"N~F"&;!!!!!"Mx."1I!!!!!!!!!!!!5"3G!!!!!!!!!"1Q
!!!!!!!!!"No1">o!"Nr!!!!!!!!!"Nv!!!!!!!!0"?t!!!!!!!!!"=u!!!!!!!!!!!!,"C~!!!!!!!!!!!!!!!!!!!!!!!!)"Fq!!!!!!!!!"B|!!!!!!!!!!!!("Gy
!!!!!!!!!!!!!!!!!!!!!!!!("Gu!!!!!!!!!"F{!!!!!!!!!!!!)"F|!!!!!!!!!!!!!!!!!!!!!!!!+"Dt!!!!!!!!!"Ez!!!!!!!!!!!!0"?{!!!!!!!!!!!!!!!!
!!!!!!!!2"=t!!!!!!!!!">u!!!!!!!!!"Nw5":_!!!!!!!!!!!!!!!!!!!!!!!!1">u!!!!!!!!!!!!!"N~!!!!!!!!/"=4!!!!!!!!#";C!"Nx!!!!!"N|@"*&!"Nm
!"Jo<"%1!"N|#"L{!"N{6"'(!"NV!"GR!!!!!"Ny!!!!!!!!!!!!/"7;!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"@E("8H-"-=!!!!!!!!!!!!!!!!!!!!("FG$"E=+"53
!!!!!!!!!!!!!!!!!!!!!!!!!"4K!!!!!!!!!!!!!!!!!!!!4q'&!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"11!"<s!"9n!"+;!"<q$"/6!!!!!!!!!!!!!!!!!!!!
!!!!,"B`!!!!>"/J+"-F!!!!!!!!!!!!!!!!!!!!!!!!("G~!",V!!!!,"6D!"*E!!!!!!!!1"0D!"Nn#";i!!!!#"8C!!!!+"DY0"(i!"Nq!!!!!!!!04/9!!!!!!!!
D"*I!!!!!!!!!"N{!"16!"N{!"Nv4"5H!"N}!!!!!!!!!"8_!!!!!"M~1">e!!!!!!!!!!!!!!!!!!!!!!!!0"?z!!!!!!!!!!!!!">v!!!!!!!!,"Cv!!!!!!!!!!!!
!"Bz!!!!!!!!!!!!!!!!!!!!!!!!!"Eu!!!!!!!!("G{!!!!!!!!!!!!!"F|!!!!!!!!!!!!!!!!!!!!!!!!!"Ft!!!!!!!!)"F}!!!!!!!!!!!!!"E{!!!!!!!!!!!!
!!!!!!!!!!!!!"Cq!!!!!!!!0"?}!!!!!"Ny!"N~!"8e!!!!!!!!2"=w!!!!!!!!!!!!!#<c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mn#":G
!"Mp!!!!/"=S!"Nr!!!!!!!!<"%%!!!!'"H|@"*,!!!!!!!!!"N|#"##!"Na)"FT!!!!!"Nz!!!!!!!!!!!!8"7H*"4H!!!!!!!!!!!!!!!!!!!!!!!!("GE$"G6*"6/
!!!!!!!!!!!!!!!!!!!!*"?J("8I$".9!!!!!!!!!!!!!!!!!!!!!!!!#";D!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"*:!"<v!"<m
,".<!"9u!"*;!!!!!!!!!!!!!!!!!!!!!!!!+"Cb'"3L!!!!A".I!!!!!!!!!!!!!!!!!!!!!!!!!"MM!"MM!"MM!!!!)">S*"?V'"4<!"MM'"?.*"=+!!!!!"MM554/
!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MM!"D}*"=S*"?V'"4<!"MM'"?.*"=+!!!!!"MM554/!"MM!"MM!"MM!!!!!"MO!!!!!"MM!"MV!"MM!"MM!!!!)"=R
)"@V'"4<!"MM'"A/)"=,!!!!!"MM554/!"MM!"MM!"MM!"C}!"MM!!!!!"MN!"MM!"MM!"NM!!!!*"=S*"?V("2:!"MP("?.*"=,!!!!!"MM762/!"MM!"MM!"NN!!!!
!"MP!!!!!"MM!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"Ns!"Ns!"Nt!!!!!"Nq!!!!!"Ns!"Np!"Nn!"Ns!!!!!!!!!!!!!"No!"Nq!"No!"Nr!!!!!!!!!!!!!"Nn!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"L|!"8f!"Kq1"<d!!!!!!!!!!!!!!!!!);s!!!!0"?p!!!!!"Fe!%>_!"@N!"+6!"?Y."36!&?f!"MM!"MM!"MM!"Ev!"MM
!!!!!"MM!"MM!"MM!!!!!"Bu)"=S)"@V'"3:!"M{'"?.)"=+!!!!!"MM663/!"MM!"MM!!!!!"?s!!!!4";x!"MM!"MM!"MM!"Ny*"1Y)"=S)"?V'"18!!!!'"?0)"=,
A".^!"MM771/!"MM!!!!!"Kr!"A|!!!!!!!!!!!!!!!!!!!!!"Dj!"=l6"9n6"9k!!!!!!!!!"N|6"#$1"(6M"""I"&7!!!!!"Nm!">T!"Is!!!!4";W""Mg-".F!"Do
!!!!B"-G)"DK!!!!2p+,I?&.!!!!!"Nt!"BZ1">a!"Nq!!=W4";Z!"Nh3"(A;)4G)"DM!!!!!!!!!!!!<"(*"",%)"%'#"&#-"/&"";?/":D!%;z,"-G*"(*!!!!!!!!
!!!!!!!!)":d!!!!!!!!!!!!!!!!'"HJ!!!!!!!!!!!!,"Cu&";L!!!!!!!!!!!!!!!!&";N6"#7!!!!!!!!!!!!!"(E!!!!!!!!5".*!!!!!!!!!!!!!!!!+"@z!!!!
!!!!!!!!+":W5"$D!!!!!!!!+":V!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!B"-Y!!!!!!!!$"<~!!!!!!!!!!!!!!!!!!!!$"Bd!!!!)"5@!!!!%"Ch0"6=5")/6"46
+"DL<"+)!!!!-"?N!"MM!"MM!"MM!!!!)">i'"?V5"4<!"MM*"?.)"=?!!!!!"MM'64/!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MM("F~)">S'"@V5"4<!"MM
*"?.*"<+!!!!!"MM'64/!"MM!"MM!"MM*"D}!"MM!!!!!"MM!"MM!"MM!"MM!!!!)"=S'"?V5"4<!"MM)"@.)"=,!!!!!"MM'64/!"MV!"MM!"MM!!!!!"MN!!!!!"MM
!"MM!"MM!"MN+"D{*"=S("?U6"3:!"NN)"@/)">,!!!!!"MM(82.!"MM!"MM!"MM!!!!!"NP!!!!!"MM!"MM!"MM!"MM!!!!!"MP!!!!!"MM!"Nj!"Nj!"Nj!!!!!"Nj
!!!!!"Nj!"No!"Nm!"Nt!!!!!"N{!!!!!"No!"Np!"Nn!"Ns!!!!!!!!!!!!!"Np!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Kr!"Kf1"<W!"Li!"8U!!!!!!!!!"Ns
!"Ni0"?a!!!!!";^!!!!!"?c!">_!A>N38.6!"@W!"+6!"?_!"MN!"MM!"MM-"A{!"MN!!!!!"MM!"MM!"MM!!!!!!!!)"=S'"?V6"3:!!!!)"A.)"=+!!!!!"MM'73/
!"MM!"MM!!!!!!!!!!!!!!!!!"MM!"MM!"MM!!!!A".Y)"=T'"?V7"18!!!!("A/(">,*"1^!"MM'82.!"MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5":p!!!!
!"=s!!!!!!!!!!!!M""%J"%B6"#$0"+<!!!!!"Nv4";`!!!!!!!!!">`""M_B"-F!!!!!!!!,"/E)"DN!!!!I&&;2")*!!!!!!!!2!=j!"Ak!"Qr3"<Y!"=Y""MeJ"%A
#,9A)"FN%"AK!"EK+"&&2".3'"ES0"-J!#AG!!!!!"+H*"(&!!!!!!!!!!!!!!!!!"<O!!!!!!!!!!!!!"Nu."8O!!!!!!!!!!!!!"CS.":,!!!!!!!!!!!!!!!!.";+
M""#!!!!!!!!!!!!!!!!!!!!!!!!!#HH!!!!!!!!!!!!!!!!""BO!!!!!!!!!!!!*":)L"#D!!!!!!!!)";)!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"5C!!!!!!!!
;"4t!!!!!!!!!!!!)"6g!!!!1"6G>#1k@"+,("=k."9J5"55&")&H!'&3",*:"*+!!!!."?P!"MM!"MM!"MM!!!!)"=+&"?.464/!"MM)"?V(">S!!!!!"MM&"4<!"MM
!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MM!!!!)"<+&"?.464/!"MM("@V(">S!"F~!"MM&"4<!"MM!"MM!"MM!!!!!"MM!"D}!"MM!"MM!"MM!"MM!!!!)">,&"@/
464/!"MM)"?V)"=S!!!!!"MM&"4<!"MV!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MN!!!!(">,&"@/582/!"MN(#?U&"Fj!"C|!"MM&A3:!"MM!"MM!"MP!!!!!"NM
!!!!!"MM!"MM!"MM!"MP!!!!!"NM!!!!!"MM!"Mj!"Mj!"Mj!!!!!"Mj!!!!!"Mj!"Nr!"Nt!"N}!!!!!"Nr!!!!!"Np!"Nr!"Ns!!!!!!!!!"Nr!!!!!"Np!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!""Mi6"9U#"Lf""<W#"Lr!!!!!!!!!!!!3"<^!"Nk!">a!"Qs+"Gb0"?^."AWC",6/"@N.".6/"@a!"MN!"MM!"MN!!!!!"Nx!"B{
!"MM!"MM!"MM!!!!!!!!'"?+&"@.573/!!!!)"?V)"<S!!!!!"MM&"3:!"MM!"MM!!!!!!!!!!!!!!!!!"MM!"MM!"MM!!!!4"1^)!>-&"A0682.!!!!)"?V)"=T!"-Y
!"MM'"18!"MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1">q!!!!!!9m!!!!!!!!!!!!6"#$6"2P!!!!!"$=!!!!!"Nv0"?`!!!!!!!!!":`!"L_4".E!!!!!!!!
!",F""DN!!!!4"**!5&;!!!!!!!!-!Bl!!@j!!Ns1">Y!";Y!"La3+9B!"$A!"EN!!!!D")>A"%%E"'<3"2pC",`&"<g,(Cb4"8F<")&!!!!!!!!*"DW+"BN,":6!!!!
!!!!!"MX""BE,"<(!!!!!!!!!!!!!"B<.";*!!!!!!!!!!!!!!!!.";,6"#7!!!!!!!!!!!!!!!!!!!!!!!!*"1n!!!!)"*,!!!!!!!!$"@9!!!!!!!!!!!!*":(6"$D
!!!!!!!!*":(2"={!!!!!!!!!!!!F")V!!!!!!!!!!!!!",5!!!!!!!!/"<z!!!!)"60!!!!""Ev!!!!)"BP1"7m1"51#"Du%"4,."A:-"4&6"%&!"C2+"(f!!!!#"?P
!!!!!"MM!"MM!"MM!!!!("=+)"?.&54/!"MM&"?V("=S!!!!!"MM4"4<!"MM!"MM!"MM!!!!!"MM!!!!!"MM!"MM!"MM!"MM!!!!("=+)"?.&54/!"MM&"?V("=S*"D}
!"MM4"4<!"MM!"MM!"MO!!!!!"MM!!!!!"MM!"MV!"MM!"MM!!!!(!>-)"?/&54/!"MM&"@V)"=R!!!!!"MM4"4<!"MM!"MM!"MM!"F~!"MN+"C}!"MM!"MM!"MM!"MP
!!!!("=,("?.&62/!"MM&"?V("=T!!!!!"MM5"2:!"MM!"MM!"NP!!!!!"MN!!!!!"MM!"MM!"MM!"NM!!!!!"MM!!!!!"MM!"Ms!"Mt!"Mq!!!!!"Ms!!!!!"Ms!"Nr
!"Ns!!!!!!!!!"Nr!!!!!"Np!"Nq!"Nr!!!!!!!!!"Nr!!!!!"Np!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"Lp""<d""M|6"9f!!!!!!!!!!!!!!!!!">p!!!!
3"<s!!!!/$@m/"@h0"?Y.".6."ANC!,7'"H_!"MM!"MM!"MM!!!!!"MM)"Ev!"MM!"MM!"MM!"N{!!!!)"=+)"?.&63/!!!!&"@V)"=S,"Bu!"MM5-3:!"MM!"MM!!!!
!":x!!!!/"@s!"MM!"MM!"MM!!!!!#-Y)"=,)"?/'71/!"My'"?V)"=S4"1Z!"MM7"18!"MM!!!!!!!!!!!!#"Lr-"B{!!!!!!!!!!!!!"8n!"8m*"Ej1">k!!!!!!!!
!!!!!!!!!#%36"#$6"(7!"N|!"Nm!":W!!!!%"Jt0"?T!"Lg!",G!":m)"Fo4"/F""DK!!!!!K%,#";?!"N~!"Nt!"=a&"I^!"Ns!";Z/!@X!"Mh!"3G3"+A""DM)"AB
,"1,>"&%/".+#"FB,"2Y*"EZ6"9L4";M>"0:!!!!!!!!*"ER."@M1"<I!!!!!!!!!#L`""IV)"8O!!!!!!!!!!!!.">N'":O!!!!!!!!!!!!!!!!&";M!!!!!!!!!!!!
!!!!!!!!!!!!!!!!%"JG!!!!!!!!!!!!!!!!+"@a!!!!!!!!!!!!+":V!*"6!!!!!!!!+";V*"Ep!!!!!!!!!!!!2"-U!!!!!!!!!!!!/"5L!!!!!!!!!"3s!!!!!!!!
!!!!!!!!!!!!("6x@")K$"+K!!!!0",@%"5hJ,%5!%(=5"4g+"*+#">Z!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!*(""!!!!!!!!!!!!!!!!)"F}!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"E~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"@U9"4H
!!!!!!!!4"4<!!!!!!!!!!!!!!!!!!!!+"D}!!!!!!!!!!!!!!!!!!!!(">,("@/&72/!!!!&"?V("=T!!!!!!!!5"2:!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!""Ms!"<e!"N~4";i!!!!!!!!!!!!!!!!!">o!!!!!!!!!!!!/"@M1"Az0"BZ."-5."ANB0-7&"I_!!!!!!!!!!!!!!!!!!!!)"Fw!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!""J~!!!!,"Cv!!!!!"Gz!!!!!!!!!!!!!"9x!!!!."At!!!!!!!!!!!!!!!!!",E&"CH("@/'81/!"Ny'"?V""D~3"4_!!!!6"29!!!!!!!!
!!!!!"<~#"Ls-"Bz!!!!!!!!!!!!!"6m!"8j)"Fk1">m!!!!!!!!!!!!!!!!!$""5"&(5")<!"N~!"Nn!":W!!!!%"Jt/"@U!"Ie!"-H!!!!)"Fm3"3H!!!!!!!!'b""
!"=@!!!!!"Nt!"=a("G^!SNq!":X1">W!"Ce!%)B2"5A!!!!!!!!)"@A="'&-"0+#"GD!!!!'"3B!!!!("GA+"Dq1"<H!"8Q!!!!!#MR!"Hv)"8N!#.L!!!!!!!!""Ku
'"Hm!!!!!!!!!!!!&"Ij!)'l!!!!!!!!!!!!!!!!1",D&"IL!!!!!!!!!!!!!!!!!!!!!!!!+":W!!!!!!!!+";V!!!!!"$l!!!!!!!!-"0&!!!!!!!!/"6N!!!!!!!!
!!!!)"0E!!!!!#7M'"8zA")G$",N!!!!!!!!!!!!-",:!!!!!!!!!#?V!!!!!$0D!!!!!!!!!!!!!!!!&";}!!!!F")?!'%.5"1d+"*+!!!!%">X!!!!!!!!!!!!!!!!
!!!!!!!!6"9p&"?.464/!!!!)"?V(">S!!!!!!!!&"4<!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!7"8VF%""!!!!!!!!)"?V(">S!"F~!!!!&"4<!!!!
!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)4?V)"Bg!"Dt!!!!&^4<!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!(">,&"?/
682.!!!!("?V&"Fj!"C|!!!!&A3:!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nk5":V""Mg!"=X""Mm&"077"18!!!!3"<_!"Nh!n>`!MNn("Jt
0"?g-"EVC",8/"@P!!!!/Y@_!!!!!!!!!!!!!!!!!!!!!"B{!!!!!!!!!!!!!!!!!!!!5":t&"@.573/!!!!%"CH7"17!!!!!!!!%"05!!!!!!!!!!!!."A|!!!!!!!!
!!!!!!!!!!!!!!!!4"1Q5":r&"A/682.!!!!&"CH&"CH!".^!!!!&"05!!!!!!!!!!!!!!!!!!!!!"7F!!!!!!!!!!!!!!!!!!!!!!!!!"8^!!!!!!!!!!!!!!!!!!!!
!##'!"$@!!!!!"Nx0"?`!!!!!!!!!";a!"Fa3"1H!!!!!!!!!"-H!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!"Nt!!!!!!!!'"H}!!!!!!!!!!!!!!!!!!!!!!!!*"E~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!+"D}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-"B|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"Ik5":A0".9""M|6"9f!!!!!!!!!!!!
!!!!!!!!!!!!)"Fw!!!!!!!!!!!!!!!!!!!!!!!!+"Dv!!!!!!!!!!!!!!!!!":w!!!!/"@s!!!!!!!!!!!!!!!!!",F!"Nz4"0Y!!!!!!!!!!!!!!!!$"Ks!!!!!!!!
!!!!!"5m*"Ej!!!!!!!!!!!!!!!!!!!!!"Ny!"Ii!"4S2"8C*"<S*"?V'.28!!!!(!?/6"7c!!!!!!!!762/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!"Lx!"M~!"9h!"Lt1"=f!!!!!!!!!!!!!!!!!!;t!!!!%"Jz!!!!!":E!">P!"7D!#+6!">Y)"6:!">i!!!!!!!!!!!!!"Ev!!!!!!!!!!!!!!!!!!!!!!!!!"Bt)"Dj
)"@V'"3:!!!!'"?.7"8V!!!!!!!!663/!!!!!!!!!!!!!"@s!!!!3"<y!!!!!!!!!!!!!"Ny*"1E)"=S)"?V'"18!!!!'"?.9"4H@"/^!!!!771/!!!!!!!!!"Ks!"A{
!!!!!!!!!!!!!!!!!!!!#"Cj!"=n6"9o!!!!!!!!!!!!!"L~!"Cs3"&6K"$&!!!!!!!!!"Nn!">T!"=b!!!!3"<X("Gd+"1H4"%,!!!!A".I!!!!!!!!"&""9"6y!!!!
!"Lg!"BZ'"Hp!"Gd!"=V)"Fi)"=U""=D:"5V!!!!!!!!="'*)"&(#"($,"1.!"4o!!!!!"0A!!!!!"Fq!!!!)";b!"9Q!!!!!!!!!!!!'"HK)"0N!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!0",t!!!!!!!!!!!!4"69!!!!3"0/!!!!!!!!!!!!!!!!!!!!!!!!+":V!!!!!!!!+":V3")t!!!!!!!!!!!!!!!!!!!!A"-g!!!!6"#%!!!!!!!!
!".D$"Bf!"8N("7B0"5;!!!!!!!!!!!!!"(8!!!!!!!!!"8V!!!!'"4D!!!!!!!!!!!!!!!!$$Cl!"AS5"*/2#'+*"EL<"**!!!!+">Y!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("G~!!!!C"#"!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"E}!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"@.&"CH!!!!!!!!'64/!!!!!!!!!!!!("G{!!!!!!!!!!!!!!!!!!!!!!!!+"D{*"=R'"?U7"29!!!!)"@/&"05
!!!!!!!!(82.!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Jf!"Lg1"=X!"Mk!"9V!!!!!!!!!"Nm!"Nh0"B`!!!!!";_!!!!!"?h!"?K!">N3".5!"AV
!"+8!"?a!!!!!!!!!!!!-"B{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!4";y!!!!!!!!!!!!!!!!!!!!!!!!
A".P9"4H'"?V7"18!!!!6"9R5":r*"2_!!!!6"7c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!5":e!!!!!*=u!!!!!!!!!!!!!!!!J"%@5"%&$"5S!!!!!"Nx
4";a!!!!!!!!!">`$"KaA".H!!!!!!!!+"1H!!!!!!!!-3Ag2!),!!!!!!!!!!!!!"Ak!#Nr3"<Y!#=Y+"DXJ"%B0"+A&"@I("<u+"'&2"06%"GT!!!!%")%!!!!!!!!
!!!!!"=P?",.!!!!!"Nw!!!!."8L0"8I!!!!!!!!!"Lr!"Gc!!!!!!!!!!!!!"HiG"(p!!!!!!!!!!!!!!!!!!!!!"HJ!!!!!!!!!!!!!!!!!!!!!!!!*":(!!!!!!!!
)";)7"8SI"&u!!!!!!!!!!!!!!!!!!!!*"6L!!!!M""#!!!!6"0A)"?l2",+5"3L6"9m@"/T!!!!!!!!!!!!6"+u!!!!!!!!4";O!!!!1">c!!!!@"""!!!!("@j.";M
6"57!%$&D"+*)"2,:"*+,">P!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!:04_!04_)"F|!!!!!!!!!!!!!!!!!!!!!!!!!!!!*"E~!!!!!!!!!!!!!!!!!!!!%">/!!!!
!!!!!!!!&"?V("=S!!!!!!!!4"4<!!!!!!!!!!!!!!!!!!!!*"E}!!!!!!!!!!!!!"Nz!"D{!!!!!!!!!!!!!!!!&"@V)"=R!!!!!!!!4"4<!!!!!!!!!!!!!!!!!!!!
,"C|!!!!!!!!!!!!!!!!!!!!(">,'"A/&72.!!!!&"?V("=T!!!!!!!!5"2:!!!!!!!!!!!!!!!!!!!!,"C{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!"Np/"@M*"4B!!!!4";r!!!!0"?L3"-3!!!!!!!!/"@MC",50"?^!!!!!!!!!!!!!"Cy!!!!*"Ex!!!!!!!!!!!!!!!!!!!!)"=+)"?.&63/!!!!&"@V)"=S!!!!
!!!!5-3:!!!!!!!!!!!!!!!!!!!!,"Cw!!!!!!!!!!!!!!!!!!!!)"=,)"?/'71/!!!!'"?V)"=S,"Cu!!!!7"18!!!!!!!!!!!!!!!!!!!!."Ax!!!!!!!!!!!!!!!!
!"8j!"N~2"=g!!!!!!!!!!!!!!!!!##.!"Nx6"%4!!!!!!!!!!!!!!!!&"It!!!!!!!!!!!!!"7l*"Ei!"N~!!!!!!!!!!!!5"'+!"N~!"Nr!":`-"BY!"@I!"+64"--
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2"..!!!!!!!!&"22!!!!A"->!!!!!!!!!!!!!!!!D"%,
,"3JD"+-!!!!!!!!!!!!!!!!!!!!0"/@6"76!!!!!!!!!!!!E"%-)"-,!!!!!!!!."4HE"*/!!!!!!!!!!!!!!!!>"14!!!!!!!!!!!!1"23!!!!!!!!;"45!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"">X!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"G~!!!!!!!!!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!"Dv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!"C}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,"Ca0"?:D"+5#"Lg""<W#"Lm!!!!!!!!!!!!!!!!!!!!!"A{!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!/"@z!!!!!":~!!!!!!!!!!!!!!!!4"0O!!!!!",X!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ie
0":N!"4=!!!!!!!!!!!!!!!!!!!!'"?+&"@.573/!!!!)"?V)"<S!"B{!!!!&"3:!!!!!!!!!!!!!!!!!!!!!"Az!!!!!!!!!!!!!!!!!!!!)">,&"A0682.!!!!)"?V
)"=T!!!!!!!!'"18!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2"=d!!!!!"8j!!!!!!!!!!!!!!!!6"%6!!!!!"#0!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!#%)!!!!!"N|-"Bc!":Q!"@G4"-2!"+/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!"+A!!!!!!!!."/5!!!!!!!!!!!!!!!!(".M!!!!!!!!+"4E&"HP2"-3/"%D!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!G"%3!!!!!!!!%%JV)"4<
!!!!!!!!-"BS!!!!0"0G!!!!!!!!!!!!!"0M!!!!!!!!%"?R!!!!!!!!!!!!!!!!D"+x!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!"">P!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ny!"F|!!!!!!!!!!!!!!!!!!!!!!!!!"D}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"C}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Ai!"=H
!"*8!"Ko1"<c!!!!!!!!!!!!!!!!!"Ew!!!!!!!!!!!!!!!!!!!!!!!!!"Cv!!!!!!!!!!!!!!!!!!!!!!!!!"?r!!!!4";x!!!!!!!!!!!!!"Ny+"0F!!!!B"-X!!!!
!!!!!!!!!"Jp!!!!!!!!!!!!!!!!%"@j7"8m!!!!!!!!!"Kz!!!!%"J^%":P:"5H!!!!!!!!!!!!!!!!!!!!)"=S)"@V'"3:!!!!'"?.)"=+!!!!!!!!663/!!!!!!!!
!!!!!"Bw!!!!!!!!!!!!!!!!!!!!!!!!!"Bu)"=S)"?V'"18!!!!'"?0)"=,!!!!!!!!771/!!!!!!!!!!!!!"@w!!!!!!!!!!!!!!!!!!!!!"N{!"<g!!!!6"9j!!!!
!!!!!!!!!"Nx4"%4!!!!K"$5!!!!!!!!!!!!!"Hp!!!!!!!!!!!!!"N~""Ci5":l!!!!!!!!!"L~!!!!I"&*!!!!!"Nr!"AX4";_."AC."-3C",/!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$"&&!!!!!!!!<"%$!!!!!"HY/"6P!!!!!!!!!!!!!!!!/".31"16!!!!
!!!!!!!!!!!!!!!!D")69"/:!!!!!!!!0"-.!!!!!!!!!!!!!"IY2"/8!!!!!!!!!!!!!!!!1".<!!!!!!!!!!!!B"-7!!!!!!!!0"::!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!/">Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"D~!!!!!!!!!!!!!!!!!!!!
!!!!("G~!!!!!!!!!!!!!!!!!!!!!!!!*"E}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("G~!!!!!!!!!!!!!!!!!!!!!!!!+"D|!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Hf!"9C1"-4!"Li!"8U!!!!!!!!!!!!!!!!-"B{!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!4";y!!!!!!!!!!!!!!!!!!!!!!!!B"-N!!!!+"0Y!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%"JT:"5L%"8B!!!!!!!!
!!!!!!!!,"C{)"=S'"?V6"3:!!!!)"A.)"=+!!!!!!!!'73/!!!!!!!!!!!!-"Bz!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"=T'"?V7"18!!!!("A/(">,!!!!!!!!'82.
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!6"9_!!!!!"<o!!!!!!!!!!!!!!!!K"$6!!!!4"%6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!3"((!!!!!"Nq4";_!"AT."AEC",1."-/!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!")A!!!!!!!!!!!!!!!!!!!!""8J!!!!0"./!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!1"+&!!!!!!!!7"23!!!!/"5v!!!!!!!!&"$<!",Q!!!!!!!!%"%;9>-1!!!!!!!!-"3{!")=!!!!!!!!1">i!!!!!"1E!!!!
!!!!!!!!("6H!!!!!!!!!"2Q!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!0"4|!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"?P!!!!+"Bg.",AH"$3)".z
%"F~!"Jv!"Jw!"Jw!!!!!!!!!"Np!"Np!"Np!"Jw!!!!!!!!!!!!!!!!!!!!!"3{4"3j!!!!!"N}!"N~!"N|!!!!!";w1">e!!!!!"Nw!"Nz!"Nz!"N{!!!!0"?}!"Ns
!"NN!"NP!"NO!"NR!!!!-"Bz!!!!!"NN!"NN!"NN!"Ng!!!!!!!!!"NS!"NN!"NN!"NN!"MO!"Ey&"In!"NO!"NN!"NN!"NN!"NO!"Hl'"Hb!"NO!"NN!"NN!"NN!"NN
!"Hu'"Hk!"NN!"NN!"NN!"NN!"NN!"Hn+"Dj!"NO!"NN!"NN!"NN!"ML!"Ch-"Bl!"NS!"NN!"NN!"NO!"MK!"Af0"?k!"Na!"NO!"NN!"NO!"Nj!">e/"@Y!"Mu!"NO
!"NN!"NN!"Nv!">_3"<X#"Lx!"NN!"NN!"NN!"Nl*"2;@"/=,"Cn!"Nl!"Ml!"N`!"Ji/"@~!!!!!"N_!"Nv$">t4=""""Mh!"Nj!"Lt!!!!D")M$"Kr!"NN!"Ky0"&3
5":I'"HH'"Cd("/iE"'K1"'5*"Cl!"Cs!"JX!"JW!"JV$"Gk!"Im!"Nb!"Nb!"Nb!"Na!"Lu!"Nc!"Nt!"Nf!"Nf3"8W!"/N!!!!!!!!!!!!!!!!!"N}0"=s!$:a!"N|
!"Na!"Ne!"Ne!"Nt/"@}!"=v!!!!!"NO!"NO!"NN!#Nb!!!!!!!!!"Nj!"NN!"NO!"NN!"NM)"Fv!"At!"NO!"NN!"NN!"NN!"NM&"Hp!"Di!"NO!"NN!"NN!"NN!"NN
&"Ir!"Hk!"NN!"NN!"NN!"NN!"NO&"Iq!"Gi!"NO!"NN!"NN!"NN!"NN+"Dt!"Gh!"NR!"NN!"NN!"NN!"NN-"Ap!"Cg!"NV!"NO!"NN!"NN!"NM0">c!"Ab!"Nc!"NO
!"NN!"NO!"N_/"@i!">c!"Nw!"NN!"NN!"NO!"M{4";U!#=H!"Ni!"NN!"NN!"NN$"KzA".>)23=!"Kp!"Mb!"MT!"Nk-"B}""A|!!!!!"Nl""Mo/"@|4f'A!!!!!!!!
!!!!0"?X-"+B!"L^!"NS%"Jp("GL'"DK6"9hG"&,!"NN6")F$"'K9".h$"Gl$"KV$"KW$"KX+"Dt!"Ma!"Nb!"Nb!"Nb%"Jn!"Mg!"Ne!"Nt!"Nf""Mt>"1O$"8V!"N}
!!!!!!!!!!!!!!!!3"<q!">s!"Nt!"Ne!"Ne!"Nb!"N}0"?v!"?}!"Nb!"NN!"NO!"NN!!!!!!!!!!!!!"MM!"NN!"NP!"NN!"Nj-"Bs!"Eu!"NM!"NN!"NN!"NN!"NO
*"Eh!"Hq!"NO!"NN!"NN!"NN!"NO&"Ik!"Hr!"NN!"NN!"NN!"NN$"DL&"Ii!"Hq!"MN!"NN!"NN!"NN!"NO&"Ii!"Cs!"MN!"NN!"NN!"NN!"NR+"Dg!"An!"NM!"NN
!"NN!"NO!"NV-"Ba!">c!"N_!"NN!"NN!"NO!"Nd0"?e!"?g!"Nz!"NO!"NN!"NN!"Nw/"@I!":U!"Jz!"NN!"NN!"NN!"Li323=!",<!"@}!"Nm!"NT!"Nc#"Lp!">|
!"Lo!"NN!!!!,"@}!"8T!!!!!!!!!!!!3"8`""&-!"Il!"NS""Mc8"(1!"8h!"GL""Cm8"/z#"'E7"'2""Cg!!!!$"Kw$"Kw$"Kv!!!!%"Jw!"Nq!"Np!"Np!!!!!!!!
!!!!!!!!!!!!!!!!$"8x?"0l!!!!!"N|!"N}!"N~!!!!!">m4";m!!!!!"Nz!"Nz!"Ny!"N~!!!!!!!!!#Nd!"NO!"NO!"NN!"No!"Bx0"?}!#Nf!"NN!"NN!"NN!!!!
!!!!!!!!""MO!"NN!"NN!"NN!"NR!"Hn)"Fx!"NO!"NN!"NN!"NN!"NO!"Hc&"Il!"NN!"NN!"NN!"NN!"NO!"Hj'"Ht!"NN!"NN!"NN!"NN!"NN!"Cj'"Gn!"NL!"NN
!"NN!"NN!"NO!"Al+"Cg!"NL!"NO!"NN!"NN!"NS!">k-"Bf!"Nk!"NO!"NN!"NO!"Na!"?X0"?f!"Nv!"NN!"NN!"NO!"Nu!":X/"@^!"Hm!"NN!"NN!"NN!"Jx!&*7
3"3<#"Lj!"Na!"Nl!"Nl!"?n,"At!"Nv!"N_!!!!!"?zI"%&!"Nu!"Nj!"Jh!!!!7"+H""My!"NM!"Ix""&4$"De!"FJ!"8K+"3%+"8%+"8%+"8%+"8%+"8%$"#$!!!!
!!!!!!!!!!!!!!!!!!!!."-h""$0!!!!!!!!!!!!-"-GA"%6%"6d!!!!!!!!!!!!"".w!!!!5".H!!!!A",n4"'FE")9!!!!!!!!!!!!1"(=!!!!="'F,"(O!!!!#"B|
,"8b="'7!!!!!!!!!!!!+"'@,"3@,"8L,"8M,"8L,"8M,"8L1"#$!!!!!!!!!!!!!!!!!!!!!!!!!!!!2")6!!!!!!!!!!!!@"&O."-?#"0_'"Ev!!!!!!!!("3s!!!!
C"+E!!!!4"1hD")C5"'7!!!!!!!!!!!!H"'?!!!!,":X$"@j!!!!!!!!="'v,"'8!!!!!!!!!!!!="'@2"2A,"8M,"8L,"8M,"8L,"8LH"#$!!!!!!!!!!!!!!!!!!!!
!!!!!!!!I"$>!!!!!!!!)"D~5"-@)"%K!!!!!!!!!!!!#"Ew?".S1"&0-"-V!!!!"",M4"'7!")B!!!!!!!!!!!!6"(?!!!!+"'z!!!!!!!!*"Bm+"8U+"'A!!!!!!!!
!!!!="'60"3%+"8%+"8%+"8%+"8%+"8%;"#$!!!!!!!!!!!!!!!!!!!!!!!!!!!!4"):!!!!!!!!5"-h)"&84"-F!!!!!!!!!!!!!!!!4"3X!!!!!"+_!!!!*"1R"")9
3"'F!!!!!!!!!!!!!*&5!!!!*"9e+"@w!!!!:")Q+"'D<"'F!!!!!!!!!!!!+"'68"04'"9A8"01'"9O'"00/"9O'"04/"9A+"Ag."-BI""")"-Y%"F~!"Jv!"Jw!"Fw
!"De!!!!!"Np!"Np!"Np!"Jv!!!!!!!!!!!!!!!!!!!!!"3}4"3j!!!!!!!!!!!!!!!!!!!!!";w1">g!!!!!!!!!!!!!!!!!!!!!!!!0"?}!!!!!"Ni!"Nj!"Nj!"Ni
!"?j-"Bz!!!!!"Ni!"Ni!"Ni!"Ni!"B~!!!!!"Nn!"Ni!"Ni!"Ni!"Ni!"Ey&"Ir!"Nj!"Ni!"Ni!"Ni!"Ni!"Hl'"Hg!"Nj!"Ni!"Ni!"Ni!"Ni!"Hu'"Ho!"Ni!"Ni
!"Ni!"Ni!"Ni!"Hn+"Dn!"Nj!"Ni!"Ni!"Ni!"Ni!"Ch-"Bl!"Nl!"Ni!"Ni!"Ni!"Ni!"Af0"?c!"Mq!"Nj!"Ni!"Ni!"Nj!">e/"@^!"M~!"Nj!"Ni!"Ni!"Nv!">_
3"<X#"Lx!"Ni!"Ni!"Ni!"Nl*"2;@"/=,"Cq!"Nl!"Ml!"N`!"Ji9"6h!"Nt!"N_!"Nv$">t8?4(""Mh#"Lj!"Lt!!!!D"##$"CS!"NN!"Ky0"&35":I'"HH'"Cc("/i
E"'L2;""*"A=!"Cs!"JX!"JW!"JV$"Ck!"Im!"Nb!"Nb!"Nb!"Na!"Lv!"Nc!"Nt!"Nf!"Nf3"8W!"/N!!!!!!!!!!!!!!!!!"N}0"=s!$:a!!!!!"Nz!"N~!"N~!"Nt
/"@w!"=z!!!!!"Ni!"Ni!"Ni!"Ni,"Cu!!!!!!!!!"Ni!"Ni!"Ni!"Ni)"Fr!"At!"Nj!"Ni!"Ni!"Ni!"Ni&"Ip!"Dk!"Nj!"Ni!"Ni!"Ni!"Ni&"Ir!"Ho!"Ni!"Ni
!"Ni!"Ni!"Ni&"Iq!"Gn!"Nj!"Ni!"Ni!"Ni!"Ni+"Dt!"Gl!"Nk!"Ni!"Ni!"Ni!"Ni-"Bp!"C_!"Nq!"Nj!"Ni!"Ni!"Nj0"?c!"Ac!"Nz!"Nj!"Ni!"Ni!"Nj/"@i
!">c!!!!!"Ni!"Ni!"Ni!"M{4";U!#=H!"Nq!"Ni!"Ni!"Ni$"KyA".<)23=!"Kp!"Mt!"Mi!"Nk-"B}""AZ!!!!!"Nl""Mo/"@|*">G&"Ho!"N}!!!!LT#&-"#$!"KS
!"MS%"JoG"&-'"DK("GL6"9h#"Al4"-G$"""9"->$"Fl$"KW$"KW("GT*"Et!"L`!"Nb!"Nb!"Nb$"Ko!"Ng!"Ng!"Ns!"Ne!"Nw;"4U("3P!"N}!!!!!!!!!!!!!!!!
3"<q!"=f!"Ny!"N~!"N~!"N|!!!!0"?o!">|!!!!!"Ni!"Ni!"Ni!"Nu/"@y!!!!!"Nk!"Ni!"Ni!"Ni!"Nm,"Cr!"Eu!"Ni!"Ni!"Ni!"Ni!"Nj*"Ek!"Hp!"Ni!"Ni
!"Ni!"Ni!"Nj&"Io!"Gq!"Ni!"Ni!"Ni!"Ni!"Ni&"In!"Gq!"Ni!"Ni!"Ni!"Ni!"Nj&"Il!"Cs!"Ni!"Ni!"Ni!"Ni!"Nm+"Dj!"Ab!"Nj!"Ni!"Ni!"Nj!"Nq-"Bc
!">e!"Nj!"Ni!"Ni!"Nj!"Nz0"?e!"?i!"N~!"Ni!"Ni!"Ni!!!!/"@H!";V!"Ky!"Ni!"Ni!"Ni!"Lq352:!"-?!"B|!"Nk!"Ni!"N|$"Kp!"5f!"Lu!#7i!!!!-">}
'"""!!!!!!!!!!!!5`&$("#$("Cl!"NP#"Lj9"&.!"9i!"GK%"CL8"/z#"'D<"##$"AC!!!!$"Kw$"Kw$"Kq("Cj%"Jw!"Nq!"Np!"Np!!!!!!!!!!!!!!!!!!!!!!!!
$"8x?"0l!!!!!!!!!!!!!!!!!!!!!">m4";m!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#Nt!"Nj!"Nj!"Ni!"Nu!"Be0"?}!!!!!"Ni!"Ni!"Ni!"Nt!"Eu!!!!!"Ni!"Ni
!"Ni!"Ni!"Nm!"Hr)"Fx!"Ni!"Ni!"Ni!"Ni!"Nj!"Hg&"Il!"Ni!"Ni!"Ni!"Ni!"Nj!"Ho'"Ht!"Ni!"Ni!"Ni!"Ni!"Ni!"Cn'"Hn!"Ni!"Ni!"Ni!"Ni!"Nj!"Al
+"Dg!"Ni!"Ni!"Ni!"Ni!"Nm!">k-"B`!"Nm!"Ni!"Ni!"Nj!"Nq!"?X0"?f!"Nv!"Ni!"Ni!"Nj!"N}!":X/"@^!"Lm!"Ni!"Ni!"Ni!"Jx!**33"3<#"Lj!"Na!"Nl
!"Nl!"?n,"Ad!"Ni!"N_!!!!!"?z$"""!"Hu!"Nj!"Jh71""?"#"#"L^!"NM!"Ix""&4$"De!"FI!"8K+"4%+"8%+"8%+"8&+"8&+"8&$"$%!!!!!!!!!!!!!!!!!!!!
!!!!/".j%"(C!!!!,"1W!!!!."-HB"%6!"=w!!!!!!!!!!!!!!!!";9r6"'2!!!!G"'H5"&FE")9!!!!!!!!!!!!3"#"!!!!>"(F-"+Z!!!!!!!!-"8d="(9!!!!!!!!
!!!!,"&A,"4B,"8K,"8K,"8L,"8L,"8L1"$%!!!!!!!!!!!!!!!!!!!!!!!!%"C~+"2M!!!!$"(c!!!!A"&M/",=%"2l+";q!!!!!!!!!!!!!!!!I"%0!!!!5"*ED"*D
6"&6!!!!!!!!!!!!J"#$!!!!-"9X!$Ew!!!!!!!!>"(s-"&8!!!!!!!!!!!!>"'>0"4C,"8L,"8L,"8L,"8L,"8LG"$%!!!!!!!!!!!!!!!!!!!!!!!!!!!!B"(g!!!!
2"1K("C~4"-@("%K!!!!!!!!!!!!)";o:"0e0"""2"'9!!!!!"'84"&7!")A!!!!!!!!!!!!9"#$!!!!)"(w!!!!!!!!)"Fy*"8U*"(B!!!!!!!!!!!!="&6/"4&+"8&
+"8&+"8&+"8&+"8&:"$%L"#$!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!2"/j("&84"-F!!!!!!!!!!!!0"$%2":nF"##!"+_!!!!0"*;!"*;3"'F!!!!#"8g!!!!
!#+Q!!!!)"9fJ"$1!!!!:")Q+"'D<"'F!!!!!!!!!!!!+"'68"04'"9A8"01'"9O'"00/"9O'"04/"9A!!!!!!!!!!!!9"&G$"AC4";i$"Kw$"Kl&"If("Cj+"Dq!"Nq
!"Np!"Np!!!!!!!!!!!!!!!!!!!!!!!!$"8xE"*:!!!!!!!!!!!!!!!!!!!!!">m4";c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Nr!"Ni!"Ni!"Nh!"Nt!"Be0"?{!!!!
!"Nh!"Nh!"Nh!"Ns!"Et!!!!!"Nh!"Nh!"Nh!"Nh!"Nl!"Hq)"Fx!"Nh!"Nh!"Nh!"Nh!"Ni!"Cf&"Il!"Nh!"Nh!"Nh!"Nh!"Ni!"Hd'"Ht!"Nh!"Nh!"Nh!"Nh!"Nh
!"Cb'"Hn!"Nh!"Nh!"Nh!"Nh!"Ni!"Aa+"Dg!"Nh!"Nh!"Nh!"Nh!"Nl!">k-"B`!"Nk!"Nh!"Nh!"Ni!"Np!"?X0"?f!"Nm!"Nh!"Nh!"Ni!"N|!":X/"@^!"Lg!"Nh
!"Nh!"Nh!"Jx!**33"3<#"Kj!"Na!"Nl!"Nl!"?m,"Ad!"Ni!"N_!!!!!"?z$"""!"Hu!"Nj!"Fh71""?"###"K^!"NN!"9@""+H$"De!"FI!"05""Hl4"0H$"""9"->
$"@H$"KW&"IR("GO*"Et!"GR!"Nb!"Nb!"Nb$"Ko!"Ng!"Ng!"Ns!"Ne!"Nw;"4U."-7!"N}!!!!!!!!!!!!!!!!3"<q!"=f!"Ns!"N}!"N}!"N{!!!!0"?o!">z!!!!
!"Nh!"Nh!"Nh!"Nt/"@y!!!!!"Nj!"Nh!"Nh!"Nh!"Nl,"Cr!"Et!"Nh!"Nh!"Nh!"Nh!"Ni*"Ej!"Hp!"Nh!"Nh!"Nh!"Nh!"Ni&"Id!"Gq!"Nh!"Nh!"Nh!"Nh!"Nh
+"Db!"Gq!"Nh!"Nh!"Nh!"Nh!"Ni&"Ia!"Cs!"Nh!"Nh!"Nh!"Nh!"Nl+"Di!"Ab!"Ni!"Nh!"Nh!"Ni!"Np-"Bb!">e!"Nj!"Nh!"Nh!"Ni!"Ny0"?e!"?i!"Nj!"Nh
!"Nh!"Nh!!!!/"@H!";V!"Kx!"Nh!"Nh!"Nh!"Lp352:!"-?!"B|!"Nk!"Nh!"N{$"Kp!"5f!"Lu!#7i!!!!-">}'"32!!!!!!!!""Mp5`&$("#$("Cl!"NP("GV9"4>
!"9i!"GL5"355":t!!!!!!Oa#!Ob!!!!)"Dh("3CI""")"-Y+"@g!"Jv!"Hw!"Fl!"De'"Hw!"Np!"Np!"Np!"Jv!!!!!!!!!!!!!!!!!!!!!"3}4&-:!!!!!!!!!!!!
!!!!!!!!!";v1">Y!!!!!!!!!!!!!!!!!!!!!!!!0"?}!!!!!"Nh!"Ni!"Ni!"Nh!"?j-"Bz!!!!!"Nh!"Nh!"Nh!"Nh!"B~!!!!!"Nm!"Nh!"Nh!"Nh!"Nh!"Ey&"Iq
!"Ni!"Nh!"Nh!"Nh!"Nh!"He'"Hf!"Ni!"Nh!"Nh!"Nh!"Nh!"Ck'"Hn!"Nh!"Nh!"Nh!"Nh!"Nh!"Hd+"Dm!"Ni!"Nh!"Nh!"Nh!"Nh!"C`-"Bk!"Nk!"Nh!"Nh!"Nh
!"Nh!"Af0"?c!"Np!"Ni!"Nh!"Nh!"Nj!">e/"@Y!"My!"Ni!"Nh!"Nh!"Nv!">_3"<X#"Lm!"Nh!"Nh!"Nh!"Nl*"2;@"/=,"Cq!"Nl!"Ml!"N`!"Ji9"6h!"Nt!"N_
!"Nv$">t@0/=""Mh#"Lj!"Lt6"""D"##$"CS!"NN!"FR/"'45":I'"HH'"32!!!!!!!!!!!!!!!!!!!!%"2j>"/k2;""*"@=!":U!"JX!"JW!"HQ$"Ck!"Cc!"Nb!"Nb
!"Nb!"Na!"Gv!"Nc!"Nt!"Nf!"Nf3"8W!"*7!!!!!!!!!!!!!!!!!"N}0"=s!$:a!!!!!"Ny!"N}!"N}!"Nt/"@w!"=t!!!!!"Nh!"Nh!"Nh!"Nh,"Cu!!!!!!!!!"Nh
!"Nh!"Nh!"Nh)"Fr!"At!"Ni!"Nh!"Nh!"Nh!"Nh&"Ip!"Dj!"Ni!"Nh!"Nh!"Nh!"Nh+"Dh!"Hn!"Nh!"Nh!"Nh!"Nh!"Nh&"IZ!"Gm!"Ni!"Nh!"Nh!"Nh!"Nh+"Dl
!"Gk!"Nj!"Nh!"Nh!"Nh!"Nh-"Bp!"C^!"Np!"Ni!"Nh!"Nh!"Ni0"?c!"Ab!"Ny!"Ni!"Nh!"Nh!"Ni/"@i!">c!"Nn!"Nh!"Nh!"Nh!"M{4";U!#=H!"Np!"Nh!"Nh
!"Nh$"KyA".<)23=!"Kp!"Ms!"Mh!"Nk-"B}""A^!!!!!"Nl""Mo/"@|3#5B&"Ho!"N}!!!!L"#&-"#$!"KS!"MS5":oC"+C'"DK("GL>"18%"=m!!!!""Mf""Dm!"Bw
,"Aq!!!!$"Md1"?fD"G{4"0S*":{+"38*";>1"3R+":s+"07+"0T+":{1"38*";>+"3R*":s4"08!"Ct*"?i$">j7"Fv("Bd,"@n("AA!!!!("AA(!AB&"AA!!!!&"AA
&!AB'#BC&#BC$#GA&#G;'!CE,!=="!KC*!@?'!FA$$J8"!L=$$@:('>9!!!!!!!!!!!!!!!!1"3A+":N+"9M+":N+"9M+":SH"#%5"##!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!4"/{!!!!5".C)"%K!!!!!!!!!!!!C"%$<"1c0"'<-"-V!!!!!"/W4"'8!")B!!!!8"7}!!!!4"/U!!!!*"(}7"#1!!!!*"Bm+"8U+"'A!!!!!!!!!!!!="'6
!!!!!!!!!!!!!!!!*"4%*":%*":%*":&*":%*":&!"&%7"$%!!!!!!!!!!!!!!!!!!!!."-h!!!!!!!!!!!!!!!!&(4^A"%6%"6d!!!!!!!!'"$#!!!!!!!!5".H!!!!
!!!!4"'GE")9!!!!!"6h!!!!,"/U!!!!="(G5"#/!!!!#"B|,"8b="'7!!!!!!!!!!!!+"'@!!!!!!!!!!!!!!!!+"4A+":N+"9M+":N+"9M+":N0"$$!###!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!C",|!!!!@"&V."-?#"0_!!!!!!!!;"$%!!!!!!!!C"+E!!!!!!!!D"*E5"'7!!!!!!!!!!!!C",U!!!!*"<^!"#2!!!!!!!!="'v,"'8
!!!!!!!!!!!!="'@!!!!!!!!!!!!!!!!/"9A'"04'"00/"9O8"04'"9A8"01'"9O!!!!+"'d@"&&D"(>2"1w!!!!>"1L!!!!("G`!!!!,":65":m!!!!!"HG!"La,"<)
6"0T!!!!!!!!&"ID$"EA!!!!!!!!!!!!!"HH3",t!!!!!!!!!!!!!!!!%"6-!!!!+"1o!!!!!!!!!!!!#"Ar!!!!!!!!*":)!!!!!!!!*":(3")t!!!!!!!!!!!!!!!!
!!!!!"->!!!!@"/A!!!!6"9S!!!!6"#$)"BW0"73*"5/&">P'(CD%(CD,"6T,"5L!!!!,"6T,"6T,"6T,"6T!!!!,"6T,"6T,"6T!!!!,"6T,"6T,"6T!!!!,"6T,"6T
,"6T!!!!,"6T,"6T,"6T!!!!,"6T,"6T,"6T!!!!,"6T,"6T,"6T!!!!,"6T,"6T,"6T!!!!,"6T,"6T,&4f)!<f0$7h,#:f+'5e*'6f&&;g-#7f*'4e/'4f,!>f("AA
&"AA%!Hy"!Hy""HY%"HY#"IS!!!!!!!!!!!!!!!!<"RX%1J^#!Dp!!!!<#RW<"RX<"RX!!!!#!Dp#!Dp#!Dp!"RX!1J^)!Dp!!!!!#RW!"RX!"RX!!!!)!Dp)!Dp)!Dp
(';>+.<>!!!!!!!!*090).;1!!!!!"NQ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"NQ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!."30.!31
!6:e!#:h-!3G/!2G.0140014!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q!"8q6"8q
!"8q6"8q!"8q6"8q!"8q6"8q.'3E!#Mr!#Mr!(Mm!(Mm!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM;!-:!!!!;!-:;!-:'!-:!!!!'!-:'!-:!(Mm!(Mm!#Mr!#Mr!#Mr!#Mr0#:>&#9>/#:>&#:>&!C@&!C@!FMh
!1M}!!!!!!!!&&A@&"AA'%Gw!%Gw%$IM!$IM$#JN!#JN'"GW!"GW)!BE$!BE)!BE$!BE1!:E$!:E(!CE$!CE-!>E$!>E!!!!%%Eg%%Eg%!Ek%$Eh%%Eg%%Eg%%Eg!!!!
%#Ei%!Ek%%Eg%%Eg%%Eg%%Eg%%Eg%%Eg%$Eh)"=I!!Jl!!Il!$Hh%!Il%!Il&$Hh'!Ce!!Il!(Cd%!Ce%!Il+(Cd#!Gj!!Il!'Ge%!Gj%!Il''Ge!!!!!!Il!!Il!!Il
!!Il!!Il!!!!%!Il%!Il%!Il%!Il%!Il!!!!!!Il!!Il!!Il!!Il!!Il!!!!%!Il%!Il%!Il%!Il%!Il!!!!!!Il!!Il!!Il!!Il!!Il!!!!%!Il%!Il%!Il%!Il%!Il
!!!!+#Ku+'Kq++Km,+Lm-!Mw-!Mw,!Lw!!!!!#Ku!'Kq!+Km!+Lm!!Mw!!Mw!!Lw&!CK*$;F*$;F*$;F+-=?&!Ca*$;F*$;F!!!!!!!!!!!!*!;g*!;f*!;f*!;f!!!!
*!;c*";c*!;d*";d*!;f*";c('<>+!Kw!!Kw!!!!5!&35!&3!!!!4!);4!);!!!!!!!!!!!!23+}!!!!!!!!!!!!!!!!!!!!!!!!!"Mg!"<g2"<g23+S!"MP!"<P2"<P
23+?!!!!!!!!!"?I!!!!/"?I!"<C2"<C!"MC23+2!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!"ML!"ML!"Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR!"Md!"Md!"Md!"Md!!QR
!!QT!"QF!!Qc!"QS!"QS!"QS!"PT!"PR!!Qc!!QT!!QC!!Qc!!QT!!QF""Kw$-Dm'!Fq!!!!!!!!!!!!!!!!!!!!!!!!23+}!!!!!!!!!!!!!!!!!!!!!!!!!"Mg!"<g
2"<g23+S!"MZ!"<Z2"<Z2)+I!!!!!!!!!"?I!!!!/"?I!#<B2#<B!#MB24+1!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"ML!"ML!#Md!"Md!"Md!"Md!"MS!"MS!"MS!"Md!"MS!"MS!"MH!"MW+"CS!"CS!"MR!"Md!"Md!"Md!"MR
!"Md!"Md!"Md!#Md!"OM!"MY!"PB!!PQ!"NP!"LB!"OZ!!OM!"PM!"PM!"PO!"ON!"PM"!Na!"PB!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!
23+}!!!!!"?I!!!!/"?I!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM""@:!!MM!!MM!!MM!!MM!3MU!3MU!3MU!3MU!3MU!3MU!3MU
!3MU!3MU!3MU!3MU!3MU!3MU#%Hi++79!!dd!(MX!!!!("`^6"`^!"MG!"MG!"MP!"<P2"<P23+?23+},"6T!!!!,"6T,"6T!!MM!!MM!!MM!!MM!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!Lv!4Lc!4Lc!4Lc!4Lc!!!!!4Lc!4Lc!4Lc!!!!!$Lc!$Lc!$Lc!!Lv!!!!!4Lc!4Lc!4Lc!!!!!$Lc!$Lc!$Lc!!!!!!Lc!!Lc!!Lc!!Lt!8Lg
!NFN!)Lv!?L`'NFN!8Lg!?L`!)Lv!2MH!2MH!2PI!2PI.$@S!$@S$2JE!2JE9!0R&!0R9!0R&!0R##55##55-(9<'(:<!!Mn!!Mn)!Ab!!!!)!Ab)!Ab)!Ab)!Ab)!Ab
)!Ab)!Ab)!Ab#!Ea!!!!#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea#!Ea$!GV!!!!$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV$!GV!!!!$!GV$!GV$!GV$!GV$!GV$!GV$!GV
$!GV+"950%.E0%.E!!!!0+0?9!2?&">>!!!!'.=q',=s')=v''=x!!!!%(E`%(E`!!!!!!!!!!!!!!!!!!!!!!!!&#HF"&DG"#HF*&CF!!!!!!!!""II!"KH")EI""IJ
"#KH)*DH!!!!!!!!!!!!!!!!""LG'"Hs!"Ht!!!!$"Ig!"I_!%L;+"DW)"AU3"<K!"BM+%9@""J=!"8@#"LL!"MK6"9J!4K9#"J=6"9@!"KL!"NK!"8J#4K9""J=!"8@
#"LL!"MK6"9J!4K9#"J=6"9@!"KL!"NK!"8J#4K9""J=!"8@#"LL!"MK6"9J!4K9#"J=6"9@!"KL!"NK!"8J#4K90">t!!!!$#Ky!"Au!!!!!"?v!"Kz!!!!!!!!."Av
!!!!!!!!!!!!!!!!!!!!!!!!)*<7!!!!!!!!'!?b!!UQ!!!!'"Ho!"Nu!"Gm("GS!"KK1!>Y!!Nl!!AZ!!!!%"EE*"Ye.#Pb8"6z5"8n!!!!.#Pb.#Pb.#Pb.#Pb.#Pb
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!UQ!!UQ!!UQ!"6z""8n!!!!"!Gj"!Gb"!G^'!Ar!!!!'!Ar'!Ar'!Ar'!Ar'!Ar'!Ar'/Ad+":H.*38'"AF,%:@!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!Fj%!Fb%!F^"!G^%!F^!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!MM!!MM!!MM!!MM%"Da+"C_&"Da!"C_!!!!!!!!,):<6!8@!!7@!"M>2!<L!!M;!"<FE")-2!*'3")'!")+0">=."@=0!><1!==!">=!"<=!!<;!!==!!ML!!ML!!ML
!!ML("?T("?T!!!!("?T("?T("?T!!!!("?T("?T+)Ct!!!!!+Cr!!^r5!^r!!KQ!!KQ!!KK!!KK<!HU!!HU<!HU!!HU,!:y!!!!*!:y!!!!#"Il#"Il#$Ro""LL!"JR
""MN!"MO""MN!"MU""MN!"MO$"KL!"MW""LL%"JR!"MN""MO!"MN""MU!"MN""MO!"KL""MW8!3u$!3u8!3u$!3u8!3u$!3u8!3u$!3u8!3u$!3u8!3u$!3u!6M^%!Is
!!Is!EM;!6M^!!Is%!Is!EM;"!LV!"Ib""MO!"MO""MZ!"Mf""MO!"MO""MZ!"Mf%"JU!"MM"!LV&"Ib!"MO""MO!"MZ""Mf!"MO""MO!"MZ""Mf!"JU""MM"'RH%'RH
#&UD!&UD!+Ry!!!!!&R~!!!!!!!!!'R}!&R~!!!!!!!!/38H!!!!"+Ry!!!!"&R~!!!!!!!!"'R}"&R~!!!!!!!!.38H"2Pr!!!!"2Pr"2Pr"2Pr%3Lo$2Pr!!!!$2Pr
$2Pr$2Pr%3Lo$2M^!2M^#2Lr#2Lr!%Mg&;Hd!;Gd!QMK!!!!/9FG,0JI()NH<!::3)Hf*)Hf!!!!!!!!!"JX!!NW!!!!!!!!0)Pf%)Pf!!!!!!!!!!!!!!!!/!>C#!=C
7$7C!$7C.";P&";P("PQ.!=B+!Wa!"PQ$!=B!!Wa&!NL2%BJ%1DC/+AI!'<H!!MJ(!D=!!!!!!!!!!!!!!!!"'K8!!MM++CC+698!+CC!+89!!CC+!98+!CC6+89!/M?
!!?M!!M?/!?M,.;N'"A`'"A`'"A`'"A`!!MM!!MM!!MM!!MM'!GS!!!!!&M~!!!!!!!!!!!!!(M}!!!!!!!!!!!!!&Ms!!Mx!!Mx!!!!&+Mi"$Vp!!Ws!!!!'"A`'"A`
!!!!'"A`'"A`!!!!'"A`'"A`!!!!'"A`'"A`'"A`'"A`'"A`'"A`!!!!'"A`'"A`!!!!'"A`'"A`!!!!'"A`'"A`!!!!'"A`'"A`)!=J.";P&";P!!WR!!WR!!WR!!WR
!!WR!!WR!!WR!!WR/,171,-73,*7,,77/,17,,77--55,,77!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)"<J(!@P'!@P!!!!!!!!!!QQ"!PJ1$AM$*NH)@A2!*NH!$AM
!!PJ'!E5!!QQ!!PJ!$AM!*NH)@A2$*NH1$AM"!PJ'!E5!!QQ+!B4&!A4%!MF!!QJ!!LF!!QQ!!QQ!!QQ!!IL!!QQ!'6C!!QQ!#KO!(OJ)!IM;&7E!!QQ'"KP!!QQ"(PJ
!"QP'8K:!8K:!!QQ!!QQ&!B4,!A4!!MF!!QJ&!LF!!QQ!!QQ!!QQ)!IL!!QQ<'6C!!QQ'#KO#(OJ!!IM!&7E!!QQ!"KP!!QQ!(PJ!"QP!8K:'8K:!!QQ$$383$83!,Mx
!/Mv!.Mk&/Me-!AV!!AV5"(*,!=='!==!!!!!!!!!%Mv!!!!",KQ&$;P,$;P'#<^)$<^!!!!!!!!,$7k,$7k,$7k#!@E!!!!!!!!!%Mv!!!!!!!!!!!!!!!!)#=T'#=T
(!=a("=a*&:@*":a!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%%EX%#DX&$DX#'HY#'HY%#FY%(EX'$AR'$AR'$AR'$AR'$AR'$AR'$AR'$AR!!!!2#*,
7%&62%&6/')47')4!!!!!!!!!$My!!!!!!!!!!!!!!!!!!!!!!!!!CLe!$Mr#$KY"CLe!$Mr!$KY"4L^("GB!!RK!!!!!$My!!!!!!!!!!!!*$:A)%;@)$;A!!!!+$:A
+%;@+$;A'!GQ!!GQ"!ew7!ew9"2G$"2G8"2G%"2G6!1N(!1N*):<+):<!!OP+!OP!!!!+'9|+'9|+)9z10,-20,-!$G:'$G:0./00./0'%FE"%FE!%GV$'DT!%GT#"J?
!!M=!!M=#"KA!$Mr!$Mr)!EF)!EF%"HA(%>8!#L<!!!!!#M=%"IG!#L<#!EL'!EL'!EL#!EL31)-31)-31)-31)-31)-31)-!!!!!!!!4$'H,!5g.!5g"!LS!!LS!!!!
+"ah!"ah"">@!!!!"">@"">@"">@!!!!"">@"">@"+Pc!+Pc$5GR$5GR!6M^!6M^!6M^!6M^(0Dv!!!!!!!!!!!!!!!!!!!!#0Dv!!!!!!!!!!!!!!!!!!!!*(9>-(9>
!!Yz!!!!!!Yz!!Yz!!Yz!!Yz00000//0(!?Q!!Yz3!Yz%!DL)":Z.,49!!dd!!dd"">@!#Kp$$JY&"Hm!!!!&"Hm&"Hm$#Jp!!M_!"Hm!!!!!"Hm!"Hm3!Yz!!!!3!Yz
3!Yz3!Yz3!Yz.*49!!!!8!Xg?!eoN&tkA!he7'_X7$_T.*49!!!!'!Xg"!eo"&tk!!he"'_X"$_T&!FB#!FB!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!#!FW#!FW!!''!!!!$!yU!&|n!2zn"@{w!!!!!!!!!!!!!!!!!!!!.%2B&!DQ%!DQ#!Yi,!7N!!G>!!x@$#K-$$++$%++!!x}!!v}!)vu#3tk
"!JK!!z}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!x}!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&">>!"NM!"NM!"NM!"NM!"NM!"NM!"MK!"MK!"NM!"NM!"NM!"NM
!"NM!"NM!"MK!"ML!"MO!"MO!"MO!"MM""ML!"NL!"NL!"NL!"LL!"NM!"NM!"NM!"NM!"NM!"NM!"MK!"MK!"NN!"NN!"NN!"NM!"NM!"NM!"MK!"MM!"MN!"MN!"MN
!"LL""ML""MK""MK""MK""LK"!L^!!L^+"5:!(Om!!!!!&Oo!&Oo!&Oo!(Om!&Oo!(Om!!!!!&Oo!&Oo!&Oo!(Om!&Oo,#8A+#8A!!MX!!!!!!MX!!MX!!MX!!MX!!!!
!!MX!!MX!!MX!BM`!!!!!=Me!=Me!<Mf!;Mg!7Mk!2Mp!,Mv!*Mx!'M{!!!!#$nW!!MG!!BK.!<I#!@E$)I9(!DD(!@O&(H;!!!!!!!!!!!!!!!!!!!!!!!!!!MZ!!Mj
!!MX!!Ma5!9P$!JP&!HY%!Id"!KJ!!LZ!!IP!!MT!!>P!!M_!!MB!!Mq!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Mp!!Ms!!Mk!!Mc&!HZ!!Mi
#!Kr!!Mg!!MQ!2M<!!HR!!Md!!Mf!!Ma!!Mp!!9a!!Mp!!!!$!Jq!!MP!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,(;V-#=d+*;V'$<e&7Ml
!!!!&0Os&-Sv#)Vz!9Mj!!!!!2Mq!+Mx!&M}!9Mj!!!!!3Mp!/Mt!*My!1Mr!!!!!+Mx!'M|!!!!'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`
!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`+.:5)!>V)!>V)!>V)!>V!!WR!!WR!!WR!!WR!!WR!!WR!!WR!!WR
)(;<,)::!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!LM!!LM!!LM!!LM!!LM!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!*(fQ
""<8""BB""GB""KB!!!!!!!!!!!!!!!!!!!!!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM%#++##++$",,#",,$#*+-!6@,!6@#"IQ#"IQ6"8t!!6v
""KX#"IN$"GV!"IG%"HR""^x3"^x""^x3"^x!!!!*!<_'!D_%"aV!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!%?BT!!!!#$Jr%?ET!6M`!0Mf(?BT!!!!"$Jr%?ET!6M`!0Mf!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#"EU!!!!'!6G-"3G'!CJ.!5b
&"bQ""IE""KW-"NR'"NY&"aQ#"JQ-"?C/"2/."2/-!2T!!Ms!!Ms(!@K'!@K"!Nj!!!!"!Nj"!Nj"!Nj!!!!"!Nj"!Nj!!MB("?T!!!!("?T("?T("?T!!!!("?T("?T
("?T!!!!("?T("?T("?T!!!!("?T("?T("?T!!!!("?T("?T("?T!!!!("?T("?T("?T!!!!("?T("?T("?T!!!!("?T("?T("?T!!!!("?T("?T("?T!!!!("?T("?T
("?T!!!!("?T("?T"">@!!!!"">@"">@"">B!!!!"">B"">B"">@!!!!"">@"">@#"HA!!!!#"HA#"HA#"HA#"HA''@A('@A'"B@&"B@!!!!!!!!!!!!!!!!!!!!*5v|
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MI!!MN$!><
-!><%!894!89(2>*)2:,'1@-%1E-)2=*$+G8%1D-#)I<)+=8'2A,&1C,*2<*()?<(*?;'*C:%+D8()>:&!BJ)+=;)*=;'+A8$+G8'+A8'+A8!)M:&+C8$+G8()?=$2G,
%$CG$*G:'+A8!!!!!!!!+#;`-$>A$$>A(%@='%@=!!MM!!MM!!MM&'D9)*=9&(B9'(A8)%<@&!CD+":D"'K>((>7%#E@,'6='!@@-!6L#!IL-!6O)"=G4"8`#"8`4"8`
#"8`!!!!!!!!&"GF""GG0!.@.!2>0!.=0!/@0"/;0#.;0'/7!!!!#"L4#"K4!!!!!!Wx!!Wx!!Wx!!Wx"3Fb-,12"3Fb'3Fb'3Fb!!!!!!!!!!!!!!!!(&??(*??(*??
))??"(Lx"-Ls))Lw)-Ls.(Yo."Ku"(Yo0"Ku),<7.!2N!!!!!!!!!!!!!!!!)!h~1'0>!!!!"!Zv"!Zv"!Zv"!Zv"!Zv"!Zv"!Zv!!!!?!Zv?!Zv?!Zv?!Zv?!Zv?!Zv
?!Zv'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`
'"A`!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!WR!!WR!!WR!!WR!!WR!!WR!!WR!!WR,/Mu!!!!,.Mv)&U~!!!!(BOb!!!!%;Ui"3Zq"+_y,3Mq!!!!)/Su$)_{"&d~
,7Ml!!!!,/Ot'-Xv"&d}(!<=-"<<%!Hx!!!!%!Hx%!Hx"!Hx!!!!"!Hx"!Hx!!LP+#8R+)7>-)7>*%<=*%<=.!2N!!!!!!T~!!T~!!T~!!T~!!T~!!T~!!!!("T~("T~
("T~("T~("T~("T~)'=?!!!!)&=@)&=@-27/+29/)2;/$%Ef/*5;+*5;.11,011,+27/+29/+2;/.05323)+,0530&/B0&/B/#1<.#1<-!Jy'!Pz.!Jy.!Pz-!Jy'!Pz
.!Jy.!Pz#!Hd"!Hv!!!!"!Hv"!Hv$!Iv!!!!$!Iv$!Iv!!:s!!!!#!Mq!!!!!!!!!!!!!!!!!!Mq!!!!6!:s!!!!!!!!!!!!!!!!(!+3(!+3<!+3<!+30'.?1(.=(!^g
!!Yp*!Yq!!Ze)!Ue!!Uf!!!!!!!!&!Di$!Di#&JC1$=D!!!!2a96"Q<9&C9:-6885,6;A$6=T-28`770mD,6dV26Re92*'S9!&U9!!Mq!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!$!6a5!6a$!6a5!6a$!6a5!6a$!6a5!6a$!6a5!6a$!6a5!6a!!!!!!!!$<hi!!!!!!!!!!!!!!!!!!!!$'h~/!/_!!OZ+!OZ!!!!
!!!!"3Be,,<n'"EN$"EN'!EN$!EN'"EN$"EM$!EN'"EN3*(6%3D;!&<D%%II!!HI2%<E$!E;!%II!!MM$!JI&3D;2&<D!%II&!HI!%<E&!E;%%II!!MM!!JI=!^b!"^b
)#>?)#>?0(1</(1<.016.0660.16+.66*4Cf'.:h+!Aq%(E9"!Dq&&E9),=:*,>:*-97*.<2-+88++88""H>'$><"!KB!!!!'1Cj'1Cj$2JH!3JH#2EE&0EE#1DJ(1DJ
-"@@""@@E"RT""RT-"@@""@@F#QR"#QR0,06-)5<!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM(!;i,!;i!#M@!$O9
"!XD)/>1!!RB"#V5*/;1**=6(+<9!!P8&*C6(->7"(J8"&O8""T=!!S9&,D8!(Q3&-D3*"6F!!cy+!SE"!LD'+C9!!ND&-E6'%D>&"PG'!QO*+=7)%A?!"M<),C:"$h@
(&A@)(B;)"M@-!UH))>=!!XP!!bq,.75!"cP'!`T$!c_!!i_''oU%!~Q$!GO#!s_&/D1!!!!,#8A+#8A""K>"">@!!!!"">@"">@,"6T!!!!,"6T,"6T,"6T!!!!,"6T
,"6T($?D($?D%!DH&!DH!!!!(!?u(!?u(!?u(!?u!!!!(!?u(!?u(!?u(!?u!!!!.!:^.!:^.!:^.!:^!!!!*!?b*!?b*!?b*!?b!!!!.!9W.!9W.!9W.!9W!!!!'!:^
'!:^'!:^'!:^!!!!&!?b&!?b&!?b&!?b!!!!(!9W(!9W(!9W(!9W!!!!!!!!!!!!!!!!!!!!!!H{!!!!!!!!!!!!!!!!!!!!!!!!!!!!&!H{!!!!!!!!+!Ac#!Ac/!.<
!+Am7*7d<!.<2!.<-+Am!*7d%!.<!%L=($?>0.03!2Mc!!Ht!2Mc&!Ht"(Jl"*Jj#(Jl#*Jj""O~""O~""O~""O~!:d`!:t_3:d`#:t_'!^h##_q*#_r!!^h!!O_"!KN
"!KN!!O_!!!!!!!!!!!!!!!!,+88,+88,+88,+883+*5).=1).A--06-/0/-00.-00.-,!BB.#884"(35"9l7"5g$"4g!"9l2"<t!"Kg$"Jg!"=u&DHO!DFB*DDB!CIQ
*,<5*,<5),<5),<5#!FE#!FE%!FE%!FE.*3:+'6?-05/$(G>-!QQ!!RR!!OJ!!OZ/#AK!!OO!!OO%"KL!!IO!!OO$&LH!$4D!#LK'9D5!!QQ.!RR!!OJ!!OZ!#AK!!OO
!!OO!"KL'!IO!!OO!&LH<$4D$#LK$9D53!=N"!N`!3I;!!OO!!OO!%LI3!=H!!OO!"FL!!LA!!OO!!MO!(7D.#F@!!OD!!=N!!N`'3I;!!OO!!OO$%LI!!=H!!OO*"FL
8!LA!!OO#!MO9(7D!#F@!!OD-)6;-)6;'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`
'"A`!!!!'"A`'"A`'"A`!!!!'"A`'"A`!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!WR!!WR!!WR!!WR!!WR!!WR!!WR!!WR,2Mr!!!!)0St$)_{#&d~,7Mm!!!!+/Tu
))Z{!!!!,:Mj!!!!(1Ws$.av#)d{,4Mp!!!!,,Mx,(M|!!!!2!4R2!4R)!4R)!4R*"<Y*"<Y2!2O2!2O+!2O+!2O1!5O1!5O)!5O)!5O""Ka"";a2";a2!+X!!Mf!":c
#":c!!W|!":c>!;d!!Mf!!|f!!Mf!!U{4":c!":c4":c!":c!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JW!!JW
*!JW*!JW(!@T(!@T-.54!!!!3(*?)!@O%!AO&!Gb"!Gb."3G!!Oq!!Oq!!!!!!!!-!AV!!MO!!AV!!!!!!WZ!!WZ!!WZ!!WZ!!WZ!!WZ!!!!!!!!!!8B!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!6!8B!!!!!!!!!!!!!!!!!!!!!!!!!!!!#!UW#!UW!!Zg!!Zg,"6J,"6J($EE"$EE$!HK#!HK$!GK$!GK"!HJ$!IJ#!HJ%!HJ#!FJ&!FJ
$!FK%!FK#!HL$!HL$!FJ%!FJ!!_@(!_@!!_A(!_A'!hD#!hD!!!!-!IU!!IU,!Np!!!!!!Wp!!Wp!!Np!!!!#!Wp#!Wp!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!(!A_&!A_-!do!!do2:BB;:BB!!!!!!!!!!!!!!!!!!!!!!!!#!PP!!!!!!!!"%On0#On&!Hp!!Hp!!!!!!!!!!MM!!MM!!MM!!MM
!!QQ!!QQ!!QQ!!QQ"!Kw"!Kw-!8k-!9k*!8k)!9k/!3</!3<!!!!/"4D/"3D/#4C/"3D!!!!."4D/"3D.#4C/"3D/$290$29/$290$29!!MM%!CC/!2B0!2B!!!!!!!!
%!Ef%!Ef%!Em'!AH%"BI""Kq""Kq!!!!&!Fb&!Fb&!Fb&!Fb&!Fb!!!!"!Fb"!Fb"!Fb"!Fb"!Fb!!!!#"LF)"D6!#FJ("GK!"NM!"NM""D6(#GJ!"NM!"NM!"NM!"KF
#(LE!"NM!"NM!"NM!"FK)8D5!"NK!(KE"8D5!'1?='2?!!!!!!!!("?2""MG1">J!"LG!!!!!!!!&!CH!!!!/#1-/&1*/%1+/#1-!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%$EG%!@K%$EG+!@K&!?R*!?R"!Vc!!Vc!"NM"'MF!"=J!'LF(<?1!!!!"!KM"!KM"!KM"!KM"">@
!!!!"">@"">@"">@!!!!"">@"">@,$B|!$C{"!Kc"!Kc!!w|$!w|)!MT!!MT)!MT!!MT)!MT!!MT)!MT!!MT%!Da&!Da%!Da&!Da%!Da&!Da%!Da&!Da/%4A.%4A!"Mf
!"Mf!!!!!!!!!!!!!!!!!!!!,!8M*!8M!!MM!!MM!!MM0!>M!!MM!!?M!#MK!!MM#!KM!!MM!!MM!!MM!!Mi!!MM!!Mn!!Mj!!Mm!!Mn#"N_#"L4#"K4&#GV"#GV&"HY
!"HY"!IX$!IX"!ZX!!ZX&!DU%!DU&!BZ'!BZ!!!!(!?d(!?d!!!!6!7v6!7v!!!!"!7v"!7v!!!!*"Ad*#Cc!!!!$"Ad"#Cc$!Fe%!Fe#!Gs%!Gs'>AM'>AM!!!!!!!!
!!!!!!!!!!!!!!!!%':=0':=)+=8*,;7(';;-';;/!8D(!8D/!3@-!3@.!4=-!4=!!!!!!!!@9;<91JK2)YZ+!ch!!!!E"12?"=:;!EG6)OP!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!j`!!mb!!zt!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!OO0!ZQ"!VG$!GV!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$%E;+,94
(.?5$"FB!!!!!!!!"!@v-!@v!!!!!!!!!!?y/!?y!!Gl'!Gl!!?l/!?l!!@t.!@t!!!!!!!!"%-=@%-=&.Eq-;8l$.Eq*;8l&.Er-;8i$.Er*;8i&.Du.<6k%.Du+<6k
1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>
1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>
1R0>.R0>1R0>.R0>1R0?.R0?1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>1R0>.R0>!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"Mn!"Ms!!!!!!!!."26
."26."26."26!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&!@r&!Aa%!Eu!!X`*&9=,&9=
+%9>-%9>'"@W!"fh!!!!&@Dx"@Jx&@Hx!@Jx"@Lx&@Dx!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"!KV"!KV'!AG&!AG&"CE+,55!!!!9!5a!!!!!!5a6".-!!!!!!!!
!!!!!!!!+$7B-$7B04FH94FH!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!-)6S-)6S-)6S-)6S-(6T-(6T-'6U!!!!,)6S,)6S,)6S,)6S,(6T,(6T,'6U*'9?,'9?
$!FT*)99,)99.'4B4*+91*+9--66,-662,,62,,6*(>>,#;B*)=<)(?=)%??*&>>%&H=14-,!!FL(!FL$!Jw!!Jw-!5?,!6?$!Fd!!!!$!Fd$!Fd%!Fd!!!!%!Fd%!Fd
,!6T!!!!,!6T,!6T-!6T!!!!-!6T-!6T!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!("?H("?H!!!!&"B`&"B`&"B`&"B`&"B`&"B`&"B`!!!!'"B`
'"B`'"B`'"B`'"B`'"B`'"B`!!QS!!QS!!!!"!cx!!cx/!<;%)D@$'EB$&A>*&A>.-55--55)!MT!!MT)!MT!!MT)!MT!!MT)!MT!!MT%!Db&!Db%!Db&!Db%!Db&!Db
%!Db&!Db"!SL&!SL'%BL!!!!'"BO'"BO&%BL!!!!&"BO&"BO!"Bs,"Bs!"Bs,"Bs"!@S-!@S#!CQ)!CQ)$<M*$<M%.@B*.@B-$99-$95(!AA&"EE.(561)..1)..-$99
-$95-,56!!!!65KF41UK-+^W,*aV((i_&(kd&%ne##sg!!wh!#yh"&xj!(zl)*g`!!!!%)dY%'e`&#dd%!ib"#hb"!kf*#eb"#l`'%eZ%)gZ$&h`'#bb&!fd&#fb"%k`
""KP%!OM'"VR!!!!@:<?90KM2/Y^-8^W5"&&)"<.!!!!!!!!!!!!!!!!!!!!!!!!(!:Z-!:Z("6)3"/-/"0/!!!!+"86!!!!!!!!!!!!,";-,"0.!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!+"BB""BB!!!!!!!!!!Oa!!Oa!!Oa!!Oa!!Oa!!Oa!!Oa!!Oa!!!!%!Oa!!!!%!Oa
%!Oa%!Oa%!Oa%!Oa%!Oa%!Oa!!Oa%!Oa-!4P.!4P"*Gi"!Gr&*Gi&!Gr+#9@+#9@+#9@+#9@-!6e)!5g1!5g&%CD&%CD!!!!1!-Z1!-Z1!-Z1!-Z1!-Z1!-Z-$6B,$6B
!!IC!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!.12...12(!AL),=9&)B</.34%!GY!!Sl.23,$!BF!!MP,#7;+!:H-34)&'A=$$IB)-@5(!BO&!CR21+,-+49-)8:$!GM
#!IS3,+6)!<C!!FF11..*!:?%!GE+#=<#!IC"!JD/-14(!AR'!CR/$0B$#IF"!RM"!_q!!!!'!FM&!GU010,""HH""HH!!^h!!!!22+*,!7T'!Bl&$CC#"II0./3+!8;
+!7C20,/&!CO#!HQ*!:K%#Vj!!fw+.;3+-:4!!Vh!!bw!!dl!!!!21*,,-74,,76!!Wf!!pr#!MN"!TU33))!!`m!!!!10-.%'D?!"MH0//0+!8<+!7C32)*$%GE#&HD
"#^e!!!!#!FG$!FM1/./"!JM!"WR,)<;+/;2+-;5%#DD$!HS!!MW*-:3'!@I%!BK/-34#!OV"!VV"#HF""JH"!KI"!KJ,*7:+!;Q!!Ha!!V_!!!!"!IJ"!KI"!JW!!Nf
.&2?"!LN"!PU03.*&!CU&!DZ-"1d!!!!!!LJ!!MK),<80-04&!DT&!EY,.74*+;8('A>$!LN#!SS.*2<+';7*'<;+-95!!Jm#!IQ"!LX'*?;'(C>+/71!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!gs6!gs(">C$!IO'!?K!!GP$!JPO$DD+"FG!!!!!!!!!!!!(#BD"!Kf!!MD!!MD!!!!!!M^!!M^
!!M^!!M^!!!!!!M^!!M^!!M^!!M^!!!!+!7R-!7R-$5?-$5?*'9@,'9@%#EH%$EF!!!!!!!!!!!!!!!!!!Mn!!Mn!!Mn!!Mn!!!!!!!!!!!!!!!!!!Mn!!Mn!!Mn!!Mn
!!!!!!!!!!!!!!!!!!Mn!!Mn!!Mn!!Mn!!!!!!!!!!!!!!!!!!!!(/0D!!!!!!7O(*0D!!!!(/0D!!!!!!7O(*0D!!!!(/0F!!!!!!7_(*0K!!!!!!7T!!!!!!7_!!7X
!!Nu<!az%!Ql&!TM"!Ns!!Og!!Pt!!U{!!ON6!^`&!PP&!PK!!OO%!_P"!PS&!QL*!=f+!=f*!>s*!>s!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!$!PM%!O^#!QR!!SU
!!QR!!Oa!!SR!!!!!!!!!!!!!!Sn"!KK"!KK!!!!!!!!!!!!22+~*!99'$99*)99.-99!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!++:9++:9++:9++:9++:9++:9
++:9++:9++:9++:9++:9++:9++:9++:9++:9("?T!!!!("?T("?T("?T!!!!("?T("?T("?T!!!!("?T("?T!!Ms!!Ms!!Ms!!Ms!!Ms!!!!!!!!!!!!!!ac.!ac%!FS
!!!!!!!!"!Hp%!Hp"!E}(!E}!!!!!!!!!!Yb!!!!!!!!!!Oc!!Oc)!MT!!MT)!MT!!MT)!MT!!MT)!MT!!MT%!Db&!Db%!Db&!Db%!Db&!Db%!Db&!Db!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!x{&!{_!!fZ!!!!!!!!!!!!!!!!!!z_!!aa!!Qn)!vT%!`V'!GH!!Mh!!Mz!!Ju'!GI!!Mi!!Mz!!Jz&!HI!!Mi!!Mz!$Lw
!!GH!!Mh!!Mz$!Ju!!GI!!Mi!!Mz$!Jz!!HI!!Mi!!Mz"$Lw!!MR%%Ia!"Ag!!MY%%Ia!"Eg!!MY"!Le!"Hg!!MR-"Ag!%Ia!!MY)"Eg!%Ia!!MY&"Hg!!Le"!JJ#!JT
!!QL!!QL!!KN#!KN!!!!!!!!,!7n#!KM,!7n!!KM!!!!%!TU!!!!"!TU%!Fx!!KO$!Fx#!KO.!1d"!GI0!1d&!GI#!AM+!AM!!?D/!?D!#HC"!LE%"?F+"?F#"FL&"FL
!!MZ!!MZ+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv
!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf
!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W
!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc
!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz
!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr
%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr"!KK"!KK
"!KK"!KK"!KK"!KK"!KK"!KK"!KK!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)!A73';?!'BC'4A:)/90
).@1)!1p1!=b64'.4!+86!+S'"@C)"@C'!GH!17*!!GG717*!!BA.4>),!BA"4?)"!J76&86!!8F'1D="!K75!9F!&76$1C=%!GG#!GG!!M:#!KT!!8B$,B>!!M:7!7B
!!JT),B>!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM.!2@/!2@-!3@/!3@+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W
,!9W!!Lc""Lo"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo
"!Lc!"Lo!!Lz"!Lz!!MU!!MU$!Fr%!Fr+!Cv!!Cv!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!&"CO!!Mf!!Mf*!9W,!9W!!Lc""Lo"!Lc!"Lo!!Lz
"!Lz!!MU!!MU$!Fr%!Fr,$7=*!>@+$8=!!!!"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr"!Rr%!9E!!!!3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr
3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr3!Rr1!9E!!bq!!bq!!!!!!!!!!!!!!kp"!jp!!a_"!`_!!!!!!!!*);:*);:('@;("@H'"@H,$7='!>@,$8=+!12!!F>!!FF
!!JF!!FJ!!IF!!FI!,7<!!BM!!Mh!!Ma!!MX!!MO!!!!!!Mk!!M|!!!!+-CA++CC*+DC,*BD"!LF-!AK"!LG'!GE-!AC(!FD!!!!!!!!!!!!!!!!3!12!!FD!!AC!!GE
!!LG!!AK!!LG!*BD!+DC!+CC!-CA!!!!!!M|!!Mk!!!!!!MO!!MX!!Ma!!Mf,!BM7,7<(!FI%!IF(!FJ$!JF(!FF(!F>!!!!!!!!!!!!!!!!#!HR#!HR!!!!#!HR#!HR
#!HR!!!!#!HR#!HR#!HR!!!!#!HR#!HR#!HR!!!!#!HR#!HR#!HR!!!!#!HR#!HR#!HR!!!!#!HR#!HR#!HR!!!!#!HR#!HR#!HR!!!!#!HR#!HR#!HR!!!!#!HR#!HR
#!HR!!!!#!HR#!HR*!;R*!;R*!;R*!;R'!E8!!!!!!>?!'18!+2=!)CE&:@4"&LH$"JL-$AJ@-.6&!HG!!!!'!E8$!<4!!>?!'18!+2=!)CE&:@4"&LH$"JL-$AJ@-.6
&!HG!!!!#!E8!!HG!-.6!$AJ!"JL!&LH):@4+)CE<+2=='180!>?/!<4!!!!#!E8!!HG!-.6!$AJ!"JL!&LH):@4+)CE<+2=='180!>?/!<4!!!!($::$$>>$!JC+!CF
(!B?!!AI!!BA!!EB!!9E$05>!-1;2C0++2C<**DD/*?D8/6>0!>G'!GC!!!!-$::-$>>!!JC!!GC!!>G!/6>!*?D!*DD!2C<-C0+=-1;605>5!9E)!EB,!BA-!AI%!B?
!!CF!!!!%)7:%%>>!%MI!%EI!(IF6F)(-4A:+-CA7+7CF7((@+.31!,(8"45"!IK!!=J!!J=!!FJ!*3=!!FM!!!!3(8:-$>J!$MJ(!FM;)3=)!EI%!I<1!=J$!IJ$"34
3!*'!+.2!6((!*8D!,DB!3B;/E*)$'JG)$EJ!!!!+'9:+'9:-'8:-'8:!!!!!!!!)!CV#!CV"!WX"!WX!!K^#!K^+!;E+!;E%!Db&!Db%!Db&!Db%!Db&!Db%!Db&!Db
)!MT!!MT)!MT!!MT)!MT!!MT)!MT!!MT!!Mj!!Ak-!Ak-!5W!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!46.295,,!!!!8+0/6)-+!!!!-'.-)+-.!!!!(20-.5--!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!^T!!dX!"VG!"rE!!l?!"^F!!OC!!OC"!SI!!TI-!b^!!b^"!XG$!XG!!Ka+!Ka%!AT)!AT'!EK
#!EK!!ET+!ET!!!!"!ZW!!ZW"!ZW!!ZW!!NM"!NM!!NM"!NM!!MM!!MM+!98!!CB!+89!,CB+698++CC6+89+!CB!!MM!!MM+!98!!CB!+89!,CB+698++CC6+89+!CB
!!MM!!MM+!98!!CB!+89!,CB+698++CC6+89+!CB!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)!;?+!;?9!2j7!6o:!.b8!2h$!2j"!6o'!.b
%!2h#!DW$!CH(!CH(!DW#!HK$"HJ"$LI'!AE!%LH$"FL(!DI#%HG$!HG%!AC#!JH$%HG#!CH%!FM##II!!JK$"HL9(5D##II#!HK#(HE'#F4$"JJ#9I5$!GK$!HK$"HL
!#KI##EI9(5D#!HK#!HK$"JG#9I5#!HM##KI&#FI!)5C##II$"JJ#!HM!)5C$#HI$"HK#'JE("@0#!IV#!IV#!Ib#!Ib&!BA'!BA%!CE&!CE&!A>(!@>&!CC&!CC%!CD
%!CD/+03!!!!/'07/'07/'07&!DI($FJ!!MK(!BB(!8;-!Ay&!>M!!Me!!MK!!FD)!==!!!!!!MC!!MS!!FM!!!!!'F@!!!!!!!!!!!!!!!!)%<<2"-1+"2,)"?;*"87
("CE("FB&"UN)"53$"9<1!=?.)7@*!9>+!:8#!CB/!263",1+"2,)!?<*"87("CE("EB)"RI("63$":=1"==.)7@*"9=+!:8#!CB/!263",1*"4,("@;*"87("CE("EB
&!UO("76$";>1"==/)6?*"9=+":7#!CB/!263",1*"4,)"?;*"87("CE("EB&"UN)"54$":=0"?>0)4?*"9<+!:8#!CA/!26!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!-"71!!!!!!!!!!!!!!!!*!=9(!=9!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!Mf!!Mf*!9W,!9W!!Lz"!Lz,"84,"52("=<
!!!!!!!!!!!!!!!!!!Mp!!Ml!!!!!!!!!!!!!!!!!!Mq!!Ml3+*5)!80(#::&!HT7!7E!!MF!!7I"!Ec#!D=!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!MA
(!@I!!N9'!E9)"BS,!BU4#:L!'MC!6MD!!MY!!AG!!=V##AO$!H:#!KG!!E?!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!ME!!EN!!?U!!FU!!FO!!>@!$L^
-!Aa-!A_-(AG!$M>!!AN!!AS!!AS!!MX5!9S+!CG3!;T)!EL!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!?L!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!)!?T'!?T((?J((?J%!IX!!IX,$;=!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!##Ik##Ik##Ik##Ik'"BJ&"BJ'"BJ&"BJ
,!9W*!9W,!9W*!9W&!Db%!Db&!Db%!Db&!Db%!Db!!QU!!QU!!QU!!QU!!QU!!QU!!!!!!!!!!!!!!!!,&6=-&6=+!7F-!7F'&F="&F=!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!-!5O-!5O-!5O-!5O-!5O!!!!!!!!!!!!!!!!!!!!!+lx!!!!!!!!!!!!!!!!!!!!!!!!'">V)">V()?o()?o!!Te!!Te!!!!4":u
!":u!!!!9#3R##3R4%5T&%5T7"5T#"5T'%@E(%@E(!Fn!!Fn"!Km"!Lo,&Az"&Az,&Az"&Az,&Az"&Az,&Az"&Az!!M}!!!!!!Kd!!9I!!KU!!MM"!L9!!ML$!JU8!6F
%!Ic!!!!!!M|!!!!!!Hc!!4D!!IS!!ML!!L:!!MN!!MW4!:K#!Kd!!!!"!KG"!JG!!!!uH=B!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!cH=BL!>K<=:<!!!!$VFE%VB@$VDC!!!!'TEG)VAA(UCF!!!!,W;=)T=?,U;>!!!!*T=>-R7A,S8@%"FG'"DD#!JD!!@L!!L@!!Dk!!MX!!Mb
!!Ml!!Ma"!Ld(!FK!!MM!!MM"!JD!!FK!!Ld!!Ma!!Ml!!Mb!!MX*!Dk"!L@.!@L!!MM!!MM)!D>!!EL!!LE!!J`&!HZ!!MZ!!Ik!!MZ(!Fj#!KE!!MM!%MI"!D>!!KE
!!Fj!!MZ%!Ik!!MZ!!HZ$!J`"!LE)!EL!!MM!%MI+!?E!!GI!!AI%!F:!";J!)LE)!EV!.M@!!M^+!CK$!?D!!BJ!!MZ!.M@!!DW!(MF2!<J#!F8,!BH&!HJ(!39$!>L
!!<J!!ML!!DY$%JI!!MW$0J>!)MB7*7=4!39!*7=!)MB!0J>!!MW!%JI*!DY!!ML2!<J-!>L(&D:!!MJ!!MM!!JQ!!MS!!MX!!MY$!JM!!MM!!MM!!MJ!!MM!!MM!!MM
!!JM!!MM!!MM!!MM!$MJ!!MM!!MM!!MM$!JU!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!M{!!MJ!!MM!!MM!!MM!!MM!!MM!!JM!!MM!!MM!!MM!!MM
!!MM!$MJ!!MM!!MM!!MM!!MM!!MM$!JM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!M_!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM!!MM
!!MM!!MM!!MM!!MM!!MM!!MM"%L<!!!!!!!!!!QZ'!@F!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!EW%&FR%%FS%#DU$#EU!!!!%%DE%%DE%$CF%#DG%"DH!!!!
%!D`%%DY%%DY%$DZ%#D^!!!!&"B>&"B>!!!!%"A3%"A3!!!!%#D>%#D>!!!!!!!!!!!!!!!!%{Gb%fGw!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!QM&"GI("BG"!KI0'/6+%47)"C?#"C?-#66,#66."52,"52.$190$19;%/9%%/9+"9:+"9:&"CE&"CE-"58-"58-"58-"58*";>*";>*";>*";>*";>*";>."3<
."3<,"6=-"6=2#*5!!Mq!!Mq##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik##Ik,!9W*!9W,!9W*!9W,!9W*!9W,!9W*!9W,!9W*!9W,!9W*!9W'"BJ&"BJ
'"BJ&"BJ'"BJ&"BJ'"BJ&"BJ'"BJ&"BJ'"BJ&"BJ!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!G8a!!!!!!!!!!!!!!!!!!!!!!!!6G8a!!!!!!!!!!!!!!!!!!!!2%.3
."1H+"6M0"/>%+>@,,>?)+7<0)4C+)4C)'8E''7C+02:!!!!!!!!!!!!!!!!#!Ku!!Ku!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!,!BB'"ED%#ED
$!G4!#MF/!?M!!MH!!MM!&KH!!?L!&MH'8A6!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!%!EE$"CD%!DE%"BD!!!!!!Sv
!!Sv!!Sv!!Sv!!Sv!!!!#!Il#!Il#!Il#!Il#!Il!!!!!!Uo!!Uo!!Uo!!Uo!!Uo!!!!"!Ko"!Ko"!Ko"!Ko"!Ko!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!&8Bx!!!!!!!!!!!!!!!!!!!!!!!!/GY`)/eu$'mu$#pk$"re%"r`$!s^$"nY?07?!!!!&(IJ&!OP/#GN.(EH-/D@+.GA+,GF!!!!"5FF'"CX%8E?"(HT&;BA
%.CM)(BT!!!!/+2P#'Ai$)Ch%)Ci%&Bk%'Fi&(Cf',@a!!!!5_2=+E=X&1Am&,@r%(@e&#9W'$9E))75'"AV%$DE'"@J'"AV!!!!'"AV'"AV'"AV!!!!'"AV'"AV%$DE
!!!!%$DE%$DE%$DE!!!!%$DE%$DE'"@J!!!!'"@J'"@J'"@J!!!!'"@J'"@J*!Dj!!Dj!!!!0#0@0"0A0!0B0&0=0%0>!!!!*#;D*";E*!;F*&;A*%;B(#?L(#?L*#<H
!!!!*#<H*"<H*#<H*#<H*#<H*#<H*#<H*#<H!"Zd%-F.0%/C'2>-/!4G*!D5/-:;+#2G!%D70:71,)=91!5G$'<=/.43-!75,!75."63,"63,!85,!85*!<W)!<W!!9l
!!9l!!9l!!9l!!!!!!!!!!!!!!!!&!D2!!MF0!>L!!LF!!MM#(KF!!=K!(KF)==1!!!!!!!!!!Sl!!Sl&"LU!"LU!!NP!!LM!!LM!!LM!!!!4":w!":w!!!!'!Gw!!Gw
""MY$"MY'"CA%"CA("BC%"BC/!16'&BB)!>A'!FC*!;:("0./'29/'29/'29/'29/'29.)3<*"<G:1JE!"yq!!!!!!!!4"Gl*"Gl$/GE!!!!$'GM$'GM$)GK$(GL$'GM
$'GM$&GN$%GO$$GP$%GO$$GP!!Qo+!Qo!!!!'&A_'&A_'&A_'$Aa()?Y!!!!!!!!$%Gp$%Gp!!!!!!!!""KQ!!Kd"!Ig%!Ig$!Kd#"KQ$"B?)"B?2"-.0"-.$!GE!!LI
!!LK!!LK!!HK!!HH!#FE!"JL!!LP!!MM!!KM!#MK#'HG%#IK#%KI!#MK!!MO(!FM*'DD$!JK#!KM!!MK#!KK#!KI!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO
!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!MO!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!JB!!LL!!IM!!LK
!"DI!$KJ!#JK!#JK'-DA('FI"&LH!!MM(!FJ%!IH&!HL$!JN!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
$!HF!!LL!!EK!!LM"(LF""LL$!JL"!LK!!MO!!Mc!!Ml%!HY"!HY!!Ml!!Mc!!!!!!!!!!!!!!!!!!!!!!!!""e{!!!!""e{""e{""e{""e{""e{"*Tx!!!!!!!!"%^}
"%_}"$Z~!!!!)*Tx!!!!!!!!"%^}!%_}#$Z~!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA#$HA)$=F!!!!)&>N)&=N
)(=L)'?M)&=N)&>N)%>O)$=P)#>Q)$>P)#>Q!!!!(&?e(&?e(&?e!!!!(&?e(&?e(&?e!!!!"!Lx!!Lx!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!23+}!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!"?I!!!!/"?I!"Mg!"<g2"<g23+S!!!!!'9y5'9y!!!!!!!!!!!!!!!!!!!!!"e{!!!!
!"e{!"e{!"e{!"e{!"e{"!Lx!!!!!!Lx!!!!++95&#E~!!!!!!!!!!!!!!!!"(7z6(7z%!E2!!MF2!<K!!MF!!MM#)KE!!<K!)KE*?;/&!BO'!BO!!fi!!!!!!fi!!!!
)(=a!!!!)%>d)%=d)'=b)&?c)%=d)%>d)$>e)#=f)">g)#>f)">g+&9Q!!!!+$9S+$9S+%9R+%9R+$9S+$9S+#9T+$9S+"9U+"9U+"9U1/,.!!!!1.,/1-,01-,01-,0
1-,01,-11--01,-11-,01-,0!!!!10--+#7=+$9A3#,09!Z`"!Z`6!^}"!^}6e$*!!!!.(4g1#2l/&3i6e$*!!!!.(4g1#2l/&3i6e$*!!!!.(4g1#2l/&3i'&9>-':=
4(68(162,!)3.'<B%'==2(95-/.6*!@<:*-6*.<5)!493513(&78,7-,0"75&'86:5)+7&/04.18&&:<./.4'%<:3+48,,:7('45/%=='$:A1152.)=7,*371.54!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!059?&59?-+?J#+?J-+?J#+?J-+?J#+?J-+AF!+AF.+>A#+>A,+>F%+>F0(>l
!(>l"!Jn"!Jn'"Cg'"Cg+!9B+!9B+!9B+!9B+":H+":H*":H*":H'#GU!#GU'#GU!#GU#"KU!"KU""Wf*"Wf""Wf*"Wf""Wh*"Wh,.65-+650+06-.540,098"eF!"eF
3#22*#22D!TT!!TTU$TT,$TTJ#23?#23J#23?#23$!BB(!BB-!=B%!=B/!1C/!1C/!1C,/75*.950#48+#48T$UU,$UU0,08.,33,"AA""AA0#9<&#9<I"DA."DA/"44
+"44*090).;1'"AV!!!!'"AV'"AV'"AV!!!!'"AV'"AV'"AV!!!!'"AV'"AV'"AV!!!!'"AV'"AV%$DE!!!!%$DE%$DE%$DE!!!!%$DE%$DE%$DE!!!!%$DE%$DE%$DE
!!!!%$DE%$DE'"@J!!!!'"@J'"@J'"@J!!!!'"@J'"@J'"@J!!!!'"@J'"@J'"@J!!!!'"@J'"@J$#GU$#GU!!!!$#GU$#GU$#GU!!!!$#GU$#GU$#GU!!!!$#GU$#GU
$#GU!!!!$#GU$#GU!!LJ%!EI,*85.+60+*93)*=5'"AD+*:1!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!
!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!!OC
]], "[\r\n]+", "")
function EquipmentData.GetLegacyBBox(objType)
    if not objType or objType <= 0 then return nil end
    local cached = EquipmentData.LegacyBBoxCache[objType]
    if cached ~= nil then
        return cached or nil
    end
    local idx = (objType - 1) * 4 + 1
    local b1, b2, b3, b4 = string.byte(EquipmentData.LegacyBBoxData, idx, idx + 3)
    if not b4 then
        EquipmentData.LegacyBBoxCache[objType] = false
        return nil
    end
    if b1 >= 94 then b1 = b1 - 3 end
    if b2 >= 94 then b2 = b2 - 3 end
    if b3 >= 94 then b3 = b3 - 3 end
    if b4 >= 94 then b4 = b4 - 3 end
    local x, y, w, h = b1 - 33, b2 - 33, b3 - 33, b4 - 33
    if w <= 0 or h <= 0 then
        EquipmentData.LegacyBBoxCache[objType] = false
        return nil
    end
    local res = { x = x, y = y, w = w, h = h }
    EquipmentData.LegacyBBoxCache[objType] = res
    return res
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

function EquipmentData.UpdateItemIcon(elementIcon, item)
    if not elementIcon or not item or not DoesWindowNameExist(elementIcon) then
        return 45, 45, 1.0
    end

    local hueId   = item.hueId or 0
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
                cached = { tex = tex, sc = sc or 1.0, w = nw, h = nh }
                EquipmentData.TileArtCache[visualType] = cached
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
    if SystemData and SystemData.Events and SystemData.Events.UPDATE_ITEM_PROPERTIES then
        WindowRegisterEventHandler("ItemProperties", SystemData.Events.UPDATE_ITEM_PROPERTIES, "ItemProperties.UpdateItemPropertiesData")
    end
end

function ItemProperties.Shutdown()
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

function ItemProperties.UpdateItemPropertiesData()
    if not WindowData or not WindowData.ItemProperties then
        return
    end
    if WindowData.ItemProperties.CurrentHover == 0 then
        ResetCustomColorFlags()
        if DoesWindowNameExist("ItemProperties") then
            WindowSetShowing("ItemProperties", false)
        end
        return
    end

    local id = WindowData.ItemProperties.CurrentHover
    local curType = WindowData.ItemProperties.CurrentType
    local curItem = ItemProperties.CurrentItemData
    if not curItem or curItem.itemId ~= id or curItem.itemType ~= curType then
        local worldItem = ItemProperties._WorldHoverItemData
        worldItem.itemId = id
        worldItem.itemType = curType
        ItemProperties.CurrentItemData = worldItem
    else
        curItem.itemType = curType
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

    if ItemProperties.CurrentItemData.itemType == WindowData.ItemProperties.TYPE_ITEM then
        local data = WindowData.ItemProperties[0]
        if data and data.PropertiesList then
            local propList = data.PropertiesList
            local propLen = table.getn(propList)
            local colorList = data.ColorList or {}
            local customTitle = WindowData.ItemProperties.CustomColorTitle
            local customBody  = WindowData.ItemProperties.CustomColorBody
            local customBody2 = WindowData.ItemProperties.CustomColorBody2

            for i = 1, propLen do
                local rawLine = propList[i]
                local cleanLine = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(rawLine)) or rawLine
                if i == 1 then
                    numLabels = numLabels + 1
                    labelText[numLabels] = cleanLine
                    if Interface and Interface.CurrentHonor == id and id ~= 0 then
                        labelColors[numLabels] = ItemProperties.HONOR_COLOR
                    elseif customTitle and customTitle.Enable and i == customTitle.LabelIndex and customTitle.NotorietyEnable then
                        local notoIdx = (tonumber(customTitle.NotorietyIndex) or 0) + 1
                        labelColors[numLabels] = (NameColor and NameColor.TextColors and NameColor.TextColors[notoIdx]) or ItemProperties.TITLE_COLOR
                    else
                        labelColors[numLabels] = ItemProperties.TITLE_COLOR
                    end
                elseif ItemProperties.CurrentItemData.detail == nil or ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
                    numLabels = numLabels + 1
                    labelText[numLabels] = cleanLine
                    local colorIdx = (numLabels * 4) - 3
                    if customBody and customBody.Enable and i == customBody.LabelIndex and customBody.Color then
                        labelColors[numLabels] = customBody.Color
                    elseif customBody2 and customBody2.Enable and i == customBody2.LabelIndex and customBody2.Color then
                        labelColors[numLabels] = customBody2.Color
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
        if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnItemHovered then
            pcall(Artemis.RunebookManager.OnItemHovered, id, labelText[1])
        end
    elseif ItemProperties.CurrentItemData.itemType == WindowData.ItemProperties.TYPE_ACTION then
        local actType = ItemProperties.CurrentItemData.actionType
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
                    numLabels = numLabels + 1
                    labelText[numLabels] = GetStringFromTid(detailTid)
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
                    numLabels = numLabels + 1
                    labelText[numLabels] = GetStringFromTid(desctid)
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
            local wasRegistered = (WindowData.ObjectTypeQuantity and WindowData.ObjectTypeQuantity[actId] ~= nil)
            if not wasRegistered then
                RegisterWindowData(WindowData.ObjectTypeQuantity.Type, actId)
            end
            local item = WindowData.ObjectTypeQuantity[actId]
            local tInfo = (HotbarSystem and HotbarSystem.GetTooltipInfoForObjectType)
                and HotbarSystem.GetTooltipInfoForObjectType(ItemProperties.CurrentItemData.itemLoc, actId)
                or nil
            if item ~= nil and item.name ~= nil then
                numLabels = numLabels + 1
                if tInfo and (tInfo.isEquipment or tInfo.charges ~= nil or tInfo.isContainer) then
                    labelText[numLabels] = item.name
                else
                    labelText[numLabels] = towstring(item.quantity or 0) .. L" " .. item.name
                end
                labelColors[numLabels] = ItemProperties.TITLE_COLOR
                if tInfo and tInfo.chargeText and tInfo.chargeText ~= L"" then
                    numLabels = numLabels + 1
                    labelText[numLabels] = tInfo.chargeText
                    labelColors[numLabels] = ItemProperties.BODY_COLOR
                end
            end
            local usedByHotbar = (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[actId] ~= nil)
            if not wasRegistered and not usedByHotbar then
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
            if ActionsWindow.ResolveActionData then
                actionData = ActionsWindow.ResolveActionData(actType, id)
            else
                if id and id >= 4000 and ActionsWindow.GetActionDataForID then
                    actionData = ActionsWindow.GetActionDataForID(id)
                end
                if not actionData and ActionsWindow.GetActionDataForType then
                    actionData = ActionsWindow.GetActionDataForType(actType)
                end
            end
            if actionData ~= nil then
                local titleW = nil
                if actionData.nameTid ~= nil and actionData.nameTid ~= 0 then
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
                if actType == SystemData.UserAction.TYPE_TOGGLE_WAR_MODE and WindowData and WindowData.PlayerStatus then
                    local W = (Artemis and Artemis.W) or StringToWString
                    local inWar = (WindowData.PlayerStatus.InWarMode == true)
                    numLabels = numLabels + 1
                    if inWar then
                        labelText[numLabels] = W("現在: 戦闘モード (WAR)")
                        labelColors[numLabels] = { r = 255, g = 105, b = 105 }
                    else
                        labelText[numLabels] = W("現在: 平和モード (PEACE)")
                        labelColors[numLabels] = { r = 125, g = 225, b = 255 }
                    end
                end
                if ItemProperties.CurrentItemData.detail == ItemProperties.DETAIL_LONG then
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
                        labelText[numLabels] = bodyW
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
        if ItemProperties.CurrentItemData.title and ItemProperties.CurrentItemData.title ~= L"" then
            numLabels = numLabels + 1
            labelText[numLabels] = ItemProperties.CurrentItemData.title
            labelColors[numLabels] = ItemProperties.TITLE_COLOR
        end
        if ItemProperties.CurrentItemData.body and ItemProperties.CurrentItemData.body ~= L"" then
            numLabels = numLabels + 1
            labelText[numLabels] = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(ItemProperties.CurrentItemData.body)) or ItemProperties.CurrentItemData.body
            labelColors[numLabels] = ItemProperties.BODY_COLOR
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
        local propWindowWidth = 90
        local curY = 6

        for i = 1, numLabels do
            local labelName = "ItemPropertiesItemLabel" .. i
            WindowSetDimensions(labelName, math.floor(320 / sc + 0.5), 18)
            WindowSetScale(labelName, sc)
            LabelSetText(labelName, labelText[i])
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

function ItemProperties.SetActiveItem(itemData)
    if itemData == nil then
        itemData = {}
    end
    if itemData.actionType == (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_USE_ITEM) then
        itemData.itemType = WindowData.ItemProperties.TYPE_ITEM
    end
    if WindowData and WindowData.ItemProperties then
        WindowData.ItemProperties.CurrentHover = itemData.itemId or 0
        WindowData.ItemProperties.CurrentType  = itemData.itemType or WindowData.ItemProperties.TYPE_NONE
        if itemData.itemType == WindowData.ItemProperties.TYPE_ITEM and (tonumber(itemData.itemId) or 0) > 0 then
            if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnItemHovered then
                pcall(Artemis.RunebookManager.OnItemHovered, itemData.itemId, nil)
            end
        end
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
    if WindowData and WindowData.ItemProperties then
        WindowData.ItemProperties.CurrentHover = 0
        WindowData.ItemProperties.CurrentType  = WindowData.ItemProperties.TYPE_NONE
        ResetCustomColorFlags()
    end
    local worldItem = ItemProperties._WorldHoverItemData
    worldItem.itemId = 0
    worldItem.itemType = 0
    ItemProperties.CurrentItemData = worldItem
    if DoesWindowNameExist("ItemProperties") then
        WindowSetShowing("ItemProperties", false)
    end
end

ItemProperties.PendingRegisteredProps = ItemProperties.PendingRegisteredProps or {}

function ItemProperties.GetObjectPropertiesArray(objectId, caller)
    if not objectId or objectId == 0 or not WindowData or not WindowData.ItemProperties then
        return nil
    end
    local wasRegistered = (WindowData.ItemProperties[objectId] ~= nil) and not ItemProperties.PendingRegisteredProps[objectId]
    if not WindowData.ItemProperties[objectId] then
        pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
        ItemProperties.PendingRegisteredProps[objectId] = true
    end
    local data = WindowData.ItemProperties[objectId]
    if data and data.PropertiesTids and #data.PropertiesTids > 0 then
        local isHovered = (WindowData.ItemProperties.CurrentHover == objectId)
        if not wasRegistered and not isHovered then
            pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
            ItemProperties.PendingRegisteredProps[objectId] = nil
        end
    end
    return data
end

function ItemProperties.BuildParamsArray(propertiesData)
    if not propertiesData or not propertiesData.PropertiesTidsParams then
        return nil
    end
    local params = {}
    local tid = nil
    for i = 1, #propertiesData.PropertiesTidsParams do
        local entry = propertiesData.PropertiesTidsParams[i]
        local entryStr = (entry ~= nil) and tostring(entry) or ""
        if string.sub(entryStr, 1, 1) == "@" then
            tid = tonumber(string.sub(entryStr, 2))
            if tid ~= nil then
                params[tid] = {}
            end
        elseif entry and type(entry) == "userdata" and wstring and wstring.find and wstring.find(entry, L"@") then
            local tidStr = tostring(wstring.gsub(entry, L"@", L""))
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
    [1050043] = true, -- crafted by ~1_NAME~ (銘:)
    [1060636] = true, -- exceptional (高品質)
    [1042886] = true, -- ~1_NUMBERS_OF_SPELLS~ Spells (魔法数)
    [1111709] = true, -- Gargoyles Only
    [1075086] = true, -- Elves Only
    [1060482] = true, -- spell channeling (魔道武器)
}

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
    local rawName = (itemObj and itemObj.name and tostring(itemObj.name)) or ""
    if rawName ~= "" then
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

function ItemProperties.IsEquipmentByNameOrType(itemObj, firstPropLineW)
    if ItemProperties.IsKnownConsumableOrStackable(itemObj) then
        return false
    end
    local W = (Artemis and Artemis.W) or towstring
    local nameW = firstPropLineW or (itemObj and itemObj.name) or nil
    if nameW and type(nameW) == "userdata" and wstring and wstring.find then
        local eqKeywordsJP = {
            "斧", "大斧", "剣", "刀", "槍", "弓", "クロスボウ", "メイス", "ハンマー", "ダガー",
            "スタッフ", "ハルバード", "バルディッシュ", "ブーツ", "シューズ", "サンダル", "ローブ",
            "クローク", "マント", "ハット", "ヘルム", "キャップ", "チュニック", "レギンス", "グローブ",
            "アーム", "ゴージェット", "シールド", "バックラー", "リング", "ブレスレット", "イヤリング",
            "ネックレス", "タリスマン", "スペルブック", "サッシュ", "エプロン", "スカート", "キルト", "シャツ"
        }
        for _, kw in ipairs(eqKeywordsJP) do
            if wstring.find(nameW, W(kw)) then
                return true
            end
        end
        local lowW = wstring.lower(nameW)
        local eqKeywordsEN = {
            L"axe", L"sword", L"katana", L"kryss", L"spear", L"bow", L"mace", L"maul", L"hammer",
            L"dagger", L"staff", L"halberd", L"bardiche", L"boots", L"shoes", L"sandals", L"robe",
            L"cloak", L"cape", L"hat", L"helm", L"tunic", L"leggings", L"gloves", L"arms", L"gorget",
            L"shield", L"buckler", L"ring", L"bracelet", L"earrings", L"necklace", L"talisman", L"spellbook"
        }
        for _, kw in ipairs(eqKeywordsEN) do
            if wstring.find(lowW, kw) then
                return true
            end
        end
    end
    return false
end

function ItemProperties.GetHotbarItemDisplayInfo(objectId, itemObj)
    local info = {
        ready          = false,
        isContainer    = false,
        containerCount = nil,
        charges        = nil,
        chargeText     = nil,
        isEquipment    = false,
    }
    if not objectId or objectId == 0 then
        return info
    end

    if not itemObj and WindowData and WindowData.ObjectInfo then
        itemObj = WindowData.ObjectInfo[objectId]
    end

    -- 1. Check if the item is a Sub-Container or Quiver
    if ContainerWindow and ContainerWindow.GetSubContainerItemCount then
        local cCnt = ContainerWindow.GetSubContainerItemCount(objectId, itemObj)
        if cCnt ~= nil then
            info.ready          = true
            info.isContainer    = true
            info.containerCount = cCnt
            return info
        end
    end

    -- 2. Inspect WindowData.ItemProperties[objectId]
    local props = ItemProperties.GetObjectPropertiesArray(objectId, "ItemProperties.GetHotbarItemDisplayInfo")
    local W = (Artemis and Artemis.W) or towstring

    if props and props.PropertiesTids and #props.PropertiesTids > 0 then
        info.ready = true

        -- 2A. Scan PropertiesTidsParams directly using '@<tid>' markers
        local rawParams = props.PropertiesTidsParams
        if rawParams then
            for i = 1, #rawParams do
                local p = rawParams[i]
                local pStr = (p ~= nil) and tostring(p) or ""
                if string.sub(pStr, 1, 1) == "@" then
                    local tidNum = tonumber(string.sub(pStr, 2))
                    if tidNum then
                        if tidNum == 1072241 or tidNum == 1073839 or tidNum == 1073840 or tidNum == 1073841 or tidNum == 1075085 then
                            local raw = string.gsub(tostring(rawParams[i + 1] or ""), ",", "")
                            local q = tonumber(raw)
                            if q ~= nil then
                                info.isContainer    = true
                                info.containerCount = q
                                return info
                            end
                        elseif ItemPropertiesInfo and ItemPropertiesInfo.ChargesTid and ItemPropertiesInfo.ChargesTid[tidNum] then
                            local tok = ItemPropertiesInfo.ChargesTid[tidNum]
                            local raw = string.gsub(tostring(rawParams[i + tok] or ""), ",", "")
                            local q = tonumber(raw)
                            if q ~= nil and info.charges == nil then
                                info.charges = q
                                if GetStringFromTid and ReplaceTokens and WindowUtils and WindowUtils.AddCommasToNumber then
                                    local tidStr = GetStringFromTid(tidNum)
                                    local tok2 = rawParams[i + 2] and tostring(rawParams[i + 2]) or ""
                                    info.chargeText = ReplaceTokens(tidStr, { WindowUtils.AddCommasToNumber(raw), WindowUtils.AddCommasToNumber(tok2) })
                                end
                            end
                        end
                    end
                end
            end
        end

        -- 2B. Also check BuildParamsArray if charges were not yet found
        if info.charges == nil and ItemPropertiesInfo and ItemPropertiesInfo.ChargesTid then
            local pMap = ItemProperties.BuildParamsArray(props)
            if pMap then
                for j = 1, #props.PropertiesTids do
                    local tid = tonumber(props.PropertiesTids[j]) or 0
                    local tok = ItemPropertiesInfo.ChargesTid[tid]
                    if tok and pMap[tid] and pMap[tid][tok] then
                        local raw = string.gsub(tostring(pMap[tid][tok]), ",", "")
                        local q = tonumber(raw)
                        if q ~= nil then
                            info.charges = q
                            break
                        end
                    end
                end
            end
        end

        -- 2C. Fallback scan on PropertiesList localized lines for charges/uses & equipment markers
        local hasEquipText = false
        if props.PropertiesList then
            for i = 2, #props.PropertiesList do
                local lineW = props.PropertiesList[i]
                if lineW and type(lineW) == "userdata" and wstring and wstring.find then
                    local lowW = wstring.lower(lineW)
                    if info.charges == nil then
                        local isChargeLine = false
                        if (wstring.find(lineW, W("チャージ")) and not wstring.find(lineW, W("チャージ時間")))
                            or wstring.find(lineW, W("使用回数"))
                            or wstring.find(lineW, W("残回数"))
                            or wstring.find(lineW, W("花びら"))
                            or (wstring.find(lowW, L"charges") and not wstring.find(lowW, L"charge time"))
                            or wstring.find(lowW, L"uses remaining")
                            or wstring.find(lowW, L"petals:")
                        then
                            isChargeLine = true
                        end
                        if isChargeLine then
                            local cleanStr = string.gsub(tostring(lineW), ",", "")
                            local numStr = string.match(cleanStr, "(%d+)")
                            if numStr and tonumber(numStr) ~= nil then
                                info.charges    = tonumber(numStr)
                                info.chargeText = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(lineW)) or lineW
                            end
                        end
                    end

                    if not hasEquipText then
                        if wstring.find(lineW, W("装備STR"))
                            or wstring.find(lineW, W("耐久性"))
                            or wstring.find(lineW, W("武器ダメージ"))
                            or wstring.find(lineW, W("物理抵抗"))
                            or wstring.find(lineW, W("炎抵抗"))
                            or wstring.find(lineW, W("冷気抵抗"))
                            or wstring.find(lineW, W("毒抵抗"))
                            or wstring.find(lineW, W("エネルギー抵抗"))
                            or wstring.find(lineW, W("両手武器"))
                            or wstring.find(lineW, W("片手武器"))
                            or wstring.find(lineW, W("必要スキル"))
                            or wstring.find(lineW, W("銘:"))
                            or wstring.find(lineW, W("高品質"))
                            or wstring.find(lineW, W("保険"))
                            or wstring.find(lineW, W("魔法数"))
                            or wstring.find(lowW, L"durability")
                            or wstring.find(lowW, L"strength requirement")
                            or wstring.find(lowW, L"weapon damage")
                            or wstring.find(lowW, L"physical resist")
                            or wstring.find(lowW, L"skill required")
                        then
                            hasEquipText = true
                        end
                    end
                end
            end
        end

        -- 2D. Determine if item is Equipment (Weapon / Armor / Clothing / Shield / Accessory / Spellbook)
        if not ItemProperties.IsKnownConsumableOrStackable(itemObj) then
            if hasEquipText then
                info.isEquipment = true
            else
                for j = 1, #props.PropertiesTids do
                    local tid = tonumber(props.PropertiesTids[j]) or 0
                    if ItemProperties.EquipmentTids[tid]
                        or (tid >= 1060400 and tid <= 1060455)
                        or (tid >= 1061166 and tid <= 1061179)
                    then
                        info.isEquipment = true
                        break
                    end
                end
                if not info.isEquipment then
                    info.isEquipment = ItemProperties.IsEquipmentByNameOrType(itemObj, props.PropertiesList and props.PropertiesList[1])
                end
            end
        end
    else
        -- Properties not yet populated by C++; infer equipment from name/type so weapons/armor never flash a false count
        info.ready       = false
        info.isEquipment = ItemProperties.IsEquipmentByNameOrType(itemObj, nil)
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

function Tooltips.CreateTextOnlyTooltip(windowName, text)
    if not text or text == L"" or text == "" then
        return
    end
    local wText = (type(text) == "wstring") and text or Artemis.W(tostring(text))
    ItemProperties.SetActiveItem({
        windowName = windowName or (SystemData.ActiveWindow and SystemData.ActiveWindow.name) or "Root",
        itemId     = 999999,
        itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
        title      = L"",
        body       = wText,
    })
end

function Tooltips.Finalize()
    -- Handled immediately by ItemProperties.SetActiveItem
end

function Tooltips.AnchorTooltip(anchorType)
    -- Positioned automatically near cursor by ItemProperties.UpdateItemPropertiesData
end

function Tooltips.ClearTooltip()
    ItemProperties.ClearMouseOverItem()
end
