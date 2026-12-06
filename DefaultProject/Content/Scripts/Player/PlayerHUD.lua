-- 플레이어 HUD: 체력 바·체력 숫자, 무기 이름·탄약, 조준점, 재장전 표시.
-- 플레이어 액터에 ScriptComponent로 붙인다. 값은 게임 값으로만 읽는다 (다른 스크립트와 직접 엮지 않는다).
--   체력: PlayerHealth.lua가 쓰는 PlayerHealth / PlayerMaxHealth / PlayerDead
--   탄약: PlayerAmmo(탄창) / PlayerReserveAmmo(별도 예비탄, -1은 무한) / PlayerMagazineSize / PlayerReloading / PlayerWeapon
--   명중: FPSCharacter.lua가 피해 적용 성공 시 PlayerHitSequence를 증가시킨다.
--   점령: DropZoneCapturePoint.lua가 쓰는 CaptureState / CaptureProgress / CaptureEnemies
--   포털: DropZoneBossPortal.lua가 쓰는 PortalLocked (닫힌 포털 앞에 서 있으면 1)
--   보스: BossRobot.lua가 쓰는 BossActive / BossHealth / BossPhase
--   메카: 메카(AMechaCharacter)에도 C++ 생성자가 이 스크립트를 붙인다. 메카 모드에서는 조종 중일 때만 위젯을 만들고,
--         체력·무기·탄약·조준점은 C++ 메카 HUD에 맡겨 숨긴다 (점령·보스·포털만 쓴다).
--   탑승: Mecha/MechaDrop.lua가 쓰는 MechaBoardPrompt (내려온 메카 옆에 서 있으면 1 → "[E] BOARD MECHA")
-- 위젯 배치는 Content/UI/PlayerHUD.widget에서 고친다.

local WIDGET_PATH = "Content/UI/PlayerHUD.widget"
local hiddenByCinematic = false
local Objectives = require("Player/DropZoneObjectiveHUD")
local DeathMenu = require("UI/DeathMenu")
local deathMenu
local WEAPON_NAMES = { [1] = "M4", [2] = "Mark23", [3] = "Vector" }
local LOW_AMMO_RATIO = 0.25
local LOW_HEALTH_RATIO = 0.3
local HEALTH_SEGMENTS = 10
local CAPTURE_DONE_SHOW_TIME = 5.0 -- 점령 완료 문구를 띄워 두는 시간 (초)
local BOSS_NAME = "FOUNDRY GOLEM"
local HIT_MARKER_DURATION = 0.18
local HIT_MARKER_FADE = 0.08
local hitMarkerRemaining, lastHitSequence = 0.0, 0

-- 반동 최대 각도를 화면 간격으로 투영한다. 크기는 엔진 UI 기준인 1080p 단위.
local CROSSHAIR = {
    designHeight = 1080.0,
    minGap = 6.0,
    barLength = 12.0,
    thickness = 2.0,
    dotSize = 3.0,
    angleScale = 1.0, -- 1이면 실제 최대 각도에 해당하는 간격. 낮추면 표시만 좁아진다.
    maxScreenFraction = 0.42,
    blendSpeed = 12.0,
}

local hud
local parts = {}
local shownHealth -- 체력 바가 부드럽게 따라가도록 표시 중인 비율
local shownGap
local crosshairLayoutAvailable = false
local captureDoneTimer = nil -- 점령 완료 문구 남은 시간 (nil이면 아직 완료 전)
local shownBossHealth -- 보스 체력바가 부드럽게 따라가도록 표시 중인 비율
local mechaMode = false -- 메카에 붙어 있으면 true
local INTERACT_TEXT = "[E]"
local BOARD_TEXT = "[E] BOARD MECHA"
local MECHA_HIDDEN = { "HealthGroup", "AmmoGroup", "ReloadText", "Crosshair",
    "CrosshairDot", "CrosshairTop", "CrosshairBottom", "CrosshairLeft", "CrosshairRight", "InteractText", "HitMarker", "BossBar", "BossName", "BossGroggyBar" }

local function Find(name)
    local ok, widget = pcall(function() return hud:Find(name) end)
    if ok then return widget end
    return nil
end

local function Destroy()
    Objectives.Destroy()
    if hud and hud:IsValid() then
        pcall(function() hud:RemoveFromViewport() end)
        pcall(function() hud:Destroy() end)
    end
    hud, parts, shownHealth, hiddenByCinematic = nil, {}, nil, false
    shownGap, crosshairLayoutAvailable = nil, false
    hitMarkerRemaining, lastHitSequence = 0.0, 0
end

local function Create()
    Destroy()
    hud = CreateWidget(WIDGET_PATH)
    if not hud then
        print("[HUD] 위젯을 열 수 없습니다: " .. WIDGET_PATH)
        return
    end
    hud:AddToViewport(10)
    lastHitSequence = GetGameValue("PlayerHitSequence", 0)
    for _, name in ipairs({ "HealthGroup", "HealthText", "AmmoGroup", "WeaponText",
        "AmmoText", "AmmoReserve", "AmmoInfinity", "ReloadText", "Crosshair",
        "CrosshairDot", "CrosshairTop", "CrosshairBottom", "CrosshairLeft", "CrosshairRight", "InteractText",
        "CaptureText", "CaptureBar", "BossName", "BossBar", "BossGroggyBar", "PortalText", "HitMarker" }) do
        parts[name] = Find(name)
    end
    for index = 1, HEALTH_SEGMENTS do parts["HealthSegment" .. index] = Find("HealthSegment" .. index) end
    local ok, method = pcall(function() return parts.CrosshairTop.SetOffsets end)
    crosshairLayoutAvailable = ok and type(method) == "function"
    if not crosshairLayoutAvailable then
        print("[HUD] SetOffsets 바인딩이 없습니다. 동적 조준점 적용에는 업데이트된 실행 파일이 필요합니다.")
    end
end

local function Valid(name)
    local widget = parts[name]
    return widget ~= nil and widget:IsValid()
end

local function UpdateHitMarker(dt, suppressed)
    local sequence = GetGameValue("PlayerHitSequence", 0)
    if suppressed then
        hitMarkerRemaining = 0.0
    elseif sequence > 0 and sequence ~= lastHitSequence then
        hitMarkerRemaining = HIT_MARKER_DURATION
    else
        hitMarkerRemaining = math.max(0.0, hitMarkerRemaining - math.max(0.0, dt))
    end
    lastHitSequence = sequence
    if Valid("HitMarker") then
        parts.HitMarker.Visible = hitMarkerRemaining > 0.0
        parts.HitMarker.Opacity = math.min(1.0, hitMarkerRemaining / HIT_MARKER_FADE)
    end
end

local function UpdateCrosshair(dt)
    local visible = GetGameValue("PlayerAiming", 0) < 1 and GetGameValue("PlayerDead", 0) < 1
        and GetGameValue("PlayerWeaponEquipped", 1) >= 1
    if Valid("Crosshair") then parts.Crosshair.Visible = visible end
    if not visible or not crosshairLayoutAvailable then return end
    for _, name in ipairs({ "CrosshairDot", "CrosshairTop", "CrosshairBottom", "CrosshairLeft", "CrosshairRight" }) do
        if not Valid(name) then return end
    end
    local width, height = GetViewportSize()
    if width <= 0 or height <= 0 then return end
    local designWidth = CROSSHAIR.designHeight * width / height
    local fov = math.max(1.0, math.min(179.0, GetGameValue("PlayerCameraFOV", 60.0)))
    local focalLength = CROSSHAIR.designHeight * 0.5 / math.tan(math.rad(fov * 0.5))
    -- 표시만 수평 반동 상한을 양쪽 축에 공통 적용한다. 실제 수직 반동 상한은 바꾸지 않는다.
    local horizontal = math.max(0.0, math.min(85.0, GetGameValue("PlayerRecoilMaxHorizontal", 0)))
    local gap = math.min(math.min(designWidth, CROSSHAIR.designHeight) * CROSSHAIR.maxScreenFraction,
        math.max(CROSSHAIR.minGap, math.tan(math.rad(horizontal)) * focalLength * CROSSHAIR.angleScale))
    local blend = CROSSHAIR.blendSpeed <= 0.0 and 1.0 or (1.0 - math.exp(-CROSSHAIR.blendSpeed * math.max(0, dt)))
    shownGap = (shownGap or gap) + (gap - (shownGap or gap)) * blend
    local length, thickness = CROSSHAIR.barLength, CROSSHAIR.thickness
    parts.CrosshairDot:SetOffsets(0, 0, CROSSHAIR.dotSize, CROSSHAIR.dotSize)
    parts.CrosshairTop:SetOffsets(0, -shownGap - length * 0.5, thickness, length)
    parts.CrosshairBottom:SetOffsets(0, shownGap + length * 0.5, thickness, length)
    parts.CrosshairLeft:SetOffsets(-shownGap - length * 0.5, 0, length, thickness)
    parts.CrosshairRight:SetOffsets(shownGap + length * 0.5, 0, length, thickness)
end

-- 점령 상태 (DropZoneCapturePoint.lua). 0 시작 전, 1 점령 중, 2 경합, 3 구역 밖, 4 완료
local function UpdateCapture(dt)
    if not Valid("CaptureText") or not Valid("CaptureBar") then return end
    local state = math.floor(GetGameValue("CaptureState", 0))
    local progress = math.max(0, math.min(1, GetGameValue("CaptureProgress", 0)))
    local text, r, g, b, showBar = nil, 0.55, 0.85, 1.0, true

    if state == 4 then
        captureDoneTimer = captureDoneTimer or CAPTURE_DONE_SHOW_TIME
        captureDoneTimer = captureDoneTimer - dt
        if captureDoneTimer > 0.0 then
            text, r, g, b, showBar = "ZONE CAPTURED - HOSTILES INCOMING", 1.0, 0.45, 0.3, false
        end
    elseif state == 1 then
        text = string.format("CAPTURING  %d%%", math.floor(progress * 100))
    elseif state == 2 then
        text, r, g, b = string.format("CONTESTED  %d%%  -  CLEAR %d HOSTILES", math.floor(progress * 100),
            math.floor(GetGameValue("CaptureEnemies", 0))), 1.0, 0.4, 0.25
    elseif state == 3 then
        text, r, g, b = string.format("RETURN TO THE ZONE  %d%%", math.floor(progress * 100)), 1.0, 0.85, 0.3
    end

    parts.CaptureText.Visible = text ~= nil
    parts.CaptureBar.Visible = text ~= nil and showBar
    if not text then return end
    parts.CaptureText:SetText(text)
    parts.CaptureText:SetTextColor(r, g, b)
    parts.CaptureBar:SetPercent(progress)
    parts.CaptureBar:SetFillColor(r, g, b)
end

-- 보스 체력바 (BossRobot.lua / BossGolem.lua). 등장(BossActive = 1)부터 죽을 때까지 보인다.
-- 그 아래 얇은 기절 게이지(BossGroggy, BossGolem만): 차오르다가 기절하면(BossStunned = 1) 남은 시간만큼 줄어든다
local function UpdateBoss(dt)
    if not Valid("BossBar") then return end
    local active = GetGameValue("BossActive", 0) >= 1
    parts.BossBar.Visible = active
    if Valid("BossName") then parts.BossName.Visible = active end
    local stunned = GetGameValue("BossStunned", 0) >= 1
    if Valid("BossGroggyBar") then
        parts.BossGroggyBar.Visible = active
        if active then
            parts.BossGroggyBar:SetPercent(math.max(0, math.min(1, GetGameValue("BossGroggy", 0))))
            if stunned then
                parts.BossGroggyBar:SetFillColor(1.0, 1.0, 1.0)
            else
                parts.BossGroggyBar:SetFillColor(1.0, 0.78, 0.15)
            end
        end
    end
    if not active then
        shownBossHealth = nil
        return
    end

    local ratio = math.max(0, math.min(1, GetGameValue("BossHealth", 1)))
    shownBossHealth = shownBossHealth or ratio
    shownBossHealth = shownBossHealth + (ratio - shownBossHealth) * math.min(1, dt * 8)
    parts.BossBar:SetPercent(shownBossHealth)

    local phase2 = GetGameValue("BossPhase", 1) >= 2
    if phase2 then
        parts.BossBar:SetFillColor(1.0, 0.1, 0.35)
    else
        parts.BossBar:SetFillColor(0.85, 0.2, 0.12)
    end
    if Valid("BossName") then
        local text = phase2 and BOSS_NAME .. "  -  ENRAGED" or BOSS_NAME
        if stunned then text = text .. "  -  STUNNED" end
        if GetGameValue("BossShield", 0) >= 1 then text = text .. "  -  USE SWORD WAVES" end
        if GetGameValue("BossCeilingWarning", 0) >= 1 then text = text .. "  -  DANGER: DESCEND" end
        parts.BossName:SetText(text)
    end
end

local function IsPlayerPawn()
    local pawn = GetPlayerPawn()
    return pawn ~= nil and pawn:IsValid() and pawn.UUID == obj.UUID
end

local function Start()
    if deathMenu then deathMenu:Destroy() end
    deathMenu = DeathMenu.new()
    mechaMode = pcall(function() return obj:GetMechaDefenseState() end)
    if mechaMode then
        Destroy() -- 조종을 받으면 Tick에서 만든다
    else
        Create()
    end
end

function BeginPlay()
    Start()
end

function OnReload()
    Start()
end

function Tick(dt)
    if deathMenu and deathMenu:Tick(dt) then return end
    if mechaMode then
        local controlled = IsPlayerPawn()
        if controlled and not hud then Create() end
        if not controlled and hud then Destroy() end
    end
    if not hud or not hud:IsValid() then return end
    -- 시네마틱(MechaDrop 강하 연출) 동안은 HUD를 내린다
    local cinematic = GetGameValue("CinematicActive", 0) >= 1
    UpdateHitMarker(dt, cinematic or mechaMode or GetGameValue("PlayerDead", 0) >= 1)
    if cinematic ~= hiddenByCinematic then
        hiddenByCinematic = cinematic
        pcall(function() if cinematic then hud:RemoveFromViewport() else hud:AddToViewport(10) end end)
    end
    if cinematic then
        if IsPlayerPawn() then Objectives.Update() end
        return
    end
    UpdateCapture(dt)
    UpdateBoss(dt)
    if Valid("PortalText") then parts.PortalText.Visible = GetGameValue("PortalLocked", 0) >= 1 end
    if IsPlayerPawn() then Objectives.Update() end
    if mechaMode then
        for _, name in ipairs(MECHA_HIDDEN) do
            if Valid(name) then parts[name].Visible = false end
        end
        return
    end
    UpdateCrosshair(dt)
    if Valid("InteractText") then
        local board = GetGameValue("MechaBoardPrompt", 0) >= 1
        parts.InteractText:SetText(board and BOARD_TEXT or INTERACT_TEXT)
        parts.InteractText.Visible = (board or GetGameValue("PlayerCanInteract", 0) >= 1)
            and GetGameValue("PlayerDead", 0) < 1
    end

    local health = GetGameValue("PlayerHealth", 0)
    local maxHealth = math.max(1, GetGameValue("PlayerMaxHealth", 1))
    local ratio = math.max(0, math.min(1, health / maxHealth))
    shownHealth = shownHealth or ratio
    shownHealth = shownHealth + (ratio - shownHealth) * math.min(1, dt * 10)
    for index = 1, HEALTH_SEGMENTS do
        local name = "HealthSegment" .. index
        if Valid(name) then
            parts[name]:SetPercent(shownHealth * HEALTH_SEGMENTS - (index - 1))
            if ratio <= LOW_HEALTH_RATIO then
                parts[name]:SetFillColor(1.0, 0.28, 0.20)
            else
                parts[name]:SetFillColor(1.0, 0.66, 0.27)
            end
        end
    end
    if Valid("HealthText") then
        if GetGameValue("PlayerDead", 0) >= 1 then
            parts.HealthText:SetText("DEAD")
        else
            parts.HealthText:SetText(string.format("%d / %d", math.ceil(health), math.floor(maxHealth)))
        end
    end

    local ammo = math.floor(GetGameValue("PlayerAmmo", 0))
    local magazine = math.max(1, math.floor(GetGameValue("PlayerMagazineSize", 1)))
    local reserveAmmo = math.floor(GetGameValue("PlayerReserveAmmo", magazine))
    local reloading = GetGameValue("PlayerReloading", 0) >= 1
    if Valid("AmmoText") then
        parts.AmmoText:SetText(tostring(ammo))
        if ammo <= magazine * LOW_AMMO_RATIO then
            parts.AmmoText:SetTextColor(1.0, 0.35, 0.3)
        else
            parts.AmmoText:SetTextColor(0.98, 0.96, 0.92)
        end
    end
    if Valid("AmmoReserve") then
        parts.AmmoReserve.Visible = reserveAmmo >= 0
        if reserveAmmo >= 0 then parts.AmmoReserve:SetText(tostring(reserveAmmo)) end
    end
    if Valid("AmmoInfinity") then parts.AmmoInfinity.Visible = reserveAmmo < 0 end
    if Valid("WeaponText") then
        parts.WeaponText:SetText(WEAPON_NAMES[math.floor(GetGameValue("PlayerWeapon", 1))] or "")
    end
    if Valid("ReloadText") then parts.ReloadText.Visible = reloading end
end

function EndPlay()
    if deathMenu then deathMenu:Destroy() end
    deathMenu = nil
    Destroy()
end
