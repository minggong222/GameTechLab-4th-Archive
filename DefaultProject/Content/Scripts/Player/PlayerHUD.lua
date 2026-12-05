-- 플레이어 HUD: 체력 바·체력 숫자, 무기 이름·탄약, 조준점, 재장전 표시.
-- 플레이어 액터에 ScriptComponent로 붙인다. 값은 게임 값으로만 읽는다 (다른 스크립트와 직접 엮지 않는다).
--   체력: PlayerHealth.lua가 쓰는 PlayerHealth / PlayerMaxHealth / PlayerDead
--   탄약: FPSCharacter.lua가 쓰는 PlayerAmmo / PlayerMagazineSize / PlayerReloading / PlayerWeapon (1=M4, 2=Mark23)
-- 위젯 배치는 Content/UI/PlayerHUD.widget에서 고친다.

local WIDGET_PATH = "Content/UI/PlayerHUD.widget"
local WEAPON_NAMES = { [1] = "M4", [2] = "Mark23" }
local LOW_AMMO_RATIO = 0.25
local LOW_HEALTH_RATIO = 0.3

local hud
local parts = {}
local shownHealth -- 체력 바가 부드럽게 따라가도록 표시 중인 비율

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
end

local function Create()
    Destroy()
    hud = CreateWidget(WIDGET_PATH)
    if not hud then
        print("[HUD] 위젯을 열 수 없습니다: " .. WIDGET_PATH)
        return
    end
    hud:AddToViewport(10)
    for _, name in ipairs({ "HealthText", "HealthBar", "WeaponText", "AmmoText", "ReloadText", "Crosshair" }) do
        parts[name] = Find(name)
    end
end

local function Valid(name)
    local widget = parts[name]
    return widget ~= nil and widget:IsValid()
end

function BeginPlay()
    Create()
end

function OnReload()
    Create()
end

-- DEBUGFX BEGIN
local dbgT, dbgI = 0, 0
local DBG = {"EnemyRobotExplosion","BulletHitMech","EnemyMechImpact","BulletHitWarrior","BulletHitSpider","BulletHitBull","BulletHitDrone","BulletHitToiletMech"}
local function DebugFx(dt)
    dbgT = dbgT + dt
    if dbgT < 0.15 then return end
    dbgT = 0; dbgI = dbgI % #DBG + 1
    local yaw = math.rad(obj.Rotation.yaw)
    local at = obj.Location + FVector(math.cos(yaw) * 6.0, math.sin(yaw) * 6.0, 1.2)
    print("[DEBUGFX] " .. DBG[dbgI] .. " at " .. tostring(at.x) .. "," .. tostring(at.y) .. "," .. tostring(at.z))
    local ok, err = pcall(function() SpawnParticle("Particles/" .. DBG[dbgI] .. ".particle", at, FRotator(), { lifetime = 1.5 }) end)
    if not ok then print("[DEBUGFX] fail " .. tostring(err)) end
end
-- DEBUGFX END
function Tick(dt)
    DebugFx(dt)
    if not hud or not hud:IsValid() then return end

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
