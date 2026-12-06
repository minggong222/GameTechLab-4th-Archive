-- 플레이어 HUD: 체력 바·체력 숫자, 무기 이름·탄약, 조준점, 재장전 표시.
-- 플레이어 액터에 ScriptComponent로 붙인다. 값은 게임 값으로만 읽는다 (다른 스크립트와 직접 엮지 않는다).
--   체력: PlayerHealth.lua가 쓰는 PlayerHealth / PlayerMaxHealth / PlayerDead
--   탄약: FPSCharacter.lua가 쓰는 PlayerAmmo / PlayerMagazineSize / PlayerReloading / PlayerWeapon (1=M4, 2=Mark23)
-- 위젯 배치는 Content/UI/PlayerHUD.widget에서 고친다.

local WIDGET_PATH = "Content/UI/PlayerHUD.widget"
local WEAPON_NAMES = { [1] = "M4", [2] = "Mark23", [3] = "Vector" }
local LOW_AMMO_RATIO = 0.25
local LOW_HEALTH_RATIO = 0.3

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

local function Find(name)
    local ok, widget = pcall(function() return hud:Find(name) end)
    if ok then return widget end
    return nil
end

local function Destroy()
    if hud and hud:IsValid() then
        pcall(function() hud:RemoveFromViewport() end)
        pcall(function() hud:Destroy() end)
    end
    hud, parts, shownHealth = nil, {}, nil
    shownGap, crosshairLayoutAvailable = nil, false
end

local function Create()
    Destroy()
    hud = CreateWidget(WIDGET_PATH)
    if not hud then
        print("[HUD] 위젯을 열 수 없습니다: " .. WIDGET_PATH)
        return
    end
    hud:AddToViewport(10)
    for _, name in ipairs({ "HealthText", "HealthBar", "WeaponText", "AmmoText", "ReloadText", "Crosshair",
        "CrosshairDot", "CrosshairTop", "CrosshairBottom", "CrosshairLeft", "CrosshairRight", "InteractText" }) do
        parts[name] = Find(name)
    end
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

function BeginPlay()
    Create()
end

function OnReload()
    Create()
end

function Tick(dt)
    if not hud or not hud:IsValid() then return end
    UpdateCrosshair(dt)
    if Valid("InteractText") then
        parts.InteractText.Visible = GetGameValue("PlayerCanInteract", 0) >= 1 and GetGameValue("PlayerDead", 0) < 1
    end

    local health = GetGameValue("PlayerHealth", 0)
    local maxHealth = math.max(1, GetGameValue("PlayerMaxHealth", 1))
    local ratio = math.max(0, math.min(1, health / maxHealth))
    shownHealth = shownHealth or ratio
    shownHealth = shownHealth + (ratio - shownHealth) * math.min(1, dt * 10)
    if Valid("HealthBar") then
        parts.HealthBar:SetPercent(shownHealth)
        if ratio <= LOW_HEALTH_RATIO then
            parts.HealthBar:SetFillColor(1.0, 0.1, 0.1)
        else
            parts.HealthBar:SetFillColor(0.85, 0.18, 0.18)
        end
    end
    if Valid("HealthText") then
        if GetGameValue("PlayerDead", 0) >= 1 then
            parts.HealthText:SetText("DEAD")
        else
            parts.HealthText:SetText(string.format("HP %d / %d", math.ceil(health), math.floor(maxHealth)))
        end
    end

    local ammo = math.floor(GetGameValue("PlayerAmmo", 0))
    local magazine = math.max(1, math.floor(GetGameValue("PlayerMagazineSize", 1)))
    local reloading = GetGameValue("PlayerReloading", 0) >= 1
    if Valid("AmmoText") then
        parts.AmmoText:SetText(string.format("%d / %d", ammo, magazine))
        if ammo <= magazine * LOW_AMMO_RATIO then
            parts.AmmoText:SetTextColor(1.0, 0.35, 0.3)
        else
            parts.AmmoText:SetTextColor(1.0, 1.0, 1.0)
        end
    end
    if Valid("WeaponText") then
        parts.WeaponText:SetText(WEAPON_NAMES[math.floor(GetGameValue("PlayerWeapon", 1))] or "")
    end
    if Valid("ReloadText") then parts.ReloadText.Visible = reloading end
end

function EndPlay()
    Destroy()
end
