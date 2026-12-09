-- 점령 지점. 점령 구역 한가운데 놓은 액터(보이지 않는 큐브 등)에 ScriptComponent로 붙인다.
-- 플레이어가 구역(반경 CONFIG.radius) 안에 있으면 진행도가 차고, 다 차면 점령 완료다.
--   - 적이 구역 안에 있어도 그대로 찬다. contestEnemies·contestSlow를 켜면 적 때문에 멈추거나 느려지게 할 수 있다
--   - 플레이어가 구역 밖에 있으면 decayRate로 조금씩 줄어든다 (다시 들어오면 남은 데서 이어 찬다)
--   - 처음 들어오면 주변 적에게 경보를 보내 점령을 막으러 오게 한다
--   - 완료되면 SetGameValue(CONFIG.gameValue, 1)을 켠다. ActivationGameValue가 이 이름인 EnemySpawner들이 그때 깨어난다
--     (bHuntPlayer + ActivationBurstCount를 켠 스포너는 한꺼번에 쏟아져 끝까지 쫓아온다)
--
-- 다른 스크립트·HUD에 주는 게임 값 (이름 앞에 CONFIG.gameValue가 붙는다. 기본 "DropZoneCaptured"):
--   <gameValue>              0 → 점령 완료되면 1. 스포너 연결은 이 값 하나로 한다
--   <gameValue>Started       플레이어가 처음 구역에 들어오면 1 (점령 전용 스포너를 걸 때 쓴다)
--   CaptureProgress          0~1 진행도 (HUD)
--   CaptureState             0 시작 전, 1 점령 중, 2 경합(적 때문에 멈춤), 3 구역 밖(줄어드는 중), 4 완료 (HUD)
--   CaptureEnemies           구역 안 적 수 (HUD)
-- 테스트: 에디터 콘솔에서 PIE 중에 `SetGameValue DropZoneCaptured 1` 이면 점령 없이 완료 상태로 바꿀 수 있다.

local EnemyCore = require("Enemy/EnemyCore")

local CONFIG = {
    gameValue = "DropZoneCaptured",
    radius = 11.0,              -- 구역 반경 (m, 수평). 드롭 패드 크기에 맞춘다
    height = 6.0,               -- 위아래로 이 범위 안이어야 구역 안이다 (캣워크 위는 제외)
    captureTime = 25.0,         -- 방해 없이 다 차는 데 걸리는 시간 (초)
    decayRate = 0.3,            -- 구역 밖에 있을 때 줄어드는 속도 (차는 속도 대비 비율)
    contestEnemies = 0,         -- 구역 안 적이 이 수 이상이면 멈춘다 (0이면 적이 있어도 멈추지 않는다)
    contestSlow = 0.0,          -- 적 1마리당 이만큼 느려진다 (0이면 안 느려진다)
    startAlertRadius = 60.0,    -- 처음 들어올 때 이 반경 안 적에게 경보
    completeAlertRadius = 200.0, -- 완료 때 이 반경 안 적에게 경보 (끝까지 쫓는다)
    completeShake = 0.5,
    completeSound = nil,        -- 완료 사운드 경로 (선택)
    ringColor = { 0.25, 0.75, 1.0, 0.55 },     -- 시작 전·점령 중
    contestColor = { 1.0, 0.35, 0.2, 0.6 },    -- 경합
    doneColor = { 0.3, 1.0, 0.4, 0.6 },        -- 완료
}

local progress = 0.0
local started = false
local completed = false
local outerRing, innerRing
local enemyCheckTimer = 0.0
local enemiesInside = 0

local function SetValue(name, value)
    pcall(function() SetGameValue(name, value) end)
end

local function Horizontal(v)
    return FVector(v.x, v.y, 0.0)
end

local function IsInside(actor)
    local offset = actor.Location - obj.Location
    return Horizontal(offset):Length() <= CONFIG.radius and math.abs(offset.z) <= CONFIG.height
end

local function CountEnemiesInside()
    local count = 0
    for _, enemy in ipairs(FindActorsInRadius(obj.Location, CONFIG.radius + 1.0, "Enemy")) do
        if IsInside(enemy) then count = count + 1 end
    end
    return count
end

local function SetRingColor(ring, color, alphaScale)
    if not ring or not ring:IsValid() then return end
    pcall(function()
        ring:SetDecalTexture(EnemyCore.RING_TEXTURE, color[1], color[2], color[3], color[4] * (alphaScale or 1.0))
    end)
end

local function CreateRings()
    -- 수명 없이(계속) 보이는 바닥 고리 두 개: 바깥은 구역, 안쪽은 진행도에 따라 커진다
    local forever = { 0.0, 0.5, 1.0e9, 0.0 }
    outerRing = EnemyCore.SpawnGroundDecal(obj.Location, CONFIG.radius, nil, CONFIG.ringColor, EnemyCore.RING_TEXTURE, forever)
    innerRing = EnemyCore.SpawnGroundDecal(obj.Location, 0.5, nil, CONFIG.ringColor, EnemyCore.RING_TEXTURE, forever)
end

local function UpdateRings(state)
    local color = CONFIG.ringColor
    if state == 2 then color = CONFIG.contestColor elseif state == 4 then color = CONFIG.doneColor end
    SetRingColor(outerRing, color)
    SetRingColor(innerRing, color, 0.8)
    if innerRing and innerRing:IsValid() then
        local size = math.max(0.5, CONFIG.radius * progress) * 2.0
        pcall(function() innerRing:SetDecalSize(FVector(2.0, size, size)) end)
    end
end

local function Complete(player)
    completed = true
    progress = 1.0
    SetValue(CONFIG.gameValue, 1)
    SetValue("CaptureProgress", 1.0)
    SetValue("CaptureState", 4)
    print("[Capture] " .. CONFIG.gameValue .. " complete")
    if player then EnemyCore.AlertInRadius(obj.Location, CONFIG.completeAlertRadius, player, 0) end
    if CONFIG.completeShake > 0.0 then pcall(function() StartCameraShake(CONFIG.completeShake) end) end
    if CONFIG.completeSound then
        pcall(function() PlaySoundAtLocation(CONFIG.completeSound, obj.Location, 1.0, 1.0) end)
    end
    UpdateRings(4)
end

function BeginPlay()
    progress = 0.0
    started = false
    local section = GetGameValue("DropZoneDevPendingSection", 0)
    completed = section == 4 or section == 5
    SetValue(CONFIG.gameValue, 0)
    SetValue(CONFIG.gameValue .. "Started", 0)
    SetValue("CaptureProgress", 0.0)
    SetValue("CaptureState", 0)
    SetValue("CaptureEnemies", 0)
    if completed then return end
    CreateRings()
    UpdateRings(0)
end

function Tick(dt)
    if completed then return end
    -- 콘솔(SetGameValue)이나 다른 스크립트가 먼저 완료시켰으면 따라간다
    if GetGameValue(CONFIG.gameValue, 0) >= 1 then
        Complete(GetPlayerPawn())
        return
    end

    enemyCheckTimer = enemyCheckTimer - dt
    if enemyCheckTimer <= 0.0 then
        enemyCheckTimer = 0.25
        enemiesInside = CountEnemiesInside()
        SetValue("CaptureEnemies", enemiesInside)
    end

    local player = GetPlayerPawn()
    local alive = player and GetGameValue("PlayerDead", 0) < 1
    local inside = alive and IsInside(player)
    local state

    if inside then
        if not started then
            started = true
            SetValue(CONFIG.gameValue .. "Started", 1)
            print("[Capture] " .. CONFIG.gameValue .. " started")
            EnemyCore.AlertInRadius(obj.Location, CONFIG.startAlertRadius, player, 1)
        end
        if CONFIG.contestEnemies > 0 and enemiesInside >= CONFIG.contestEnemies then
            state = 2
        else
            local rate = math.max(0.0, 1.0 - enemiesInside * CONFIG.contestSlow) / CONFIG.captureTime
            local multiplier = GetGameValue("DropZoneQuickMode", 0) >= 1 and 3.0 or 1.0
            progress = math.min(1.0, progress + rate * multiplier * dt)
            state = 1
        end
    elseif started then
        progress = math.max(0.0, progress - CONFIG.decayRate / CONFIG.captureTime * dt)
        state = 3
    else
        state = 0
    end

    if progress >= 1.0 then
        Complete(player)
        return
    end

    SetValue("CaptureProgress", progress)
    SetValue("CaptureState", state)
    UpdateRings(state)
end
