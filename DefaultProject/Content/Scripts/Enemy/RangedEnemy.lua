-- 원거리 적: 대상과 일정 거리를 유지하며, 조준 예고(바닥 점선) 뒤 바닥을 미끄러지는 구체를 쏜다.
-- 너무 가까우면 뒷걸음질, 너무 멀면 다가간다. 체력이 낮고 맞으면 잘 밀린다.
-- Character 액터에 ScriptComponent로 붙인다 (메시·애님 블루프린트는 에디터에서 지정).
-- 스포너에서: SpawnActor("Character", pos, nil, { script = "Content/Scripts/Enemy/RangedEnemy.lua",
--                                                 args = { maxHealth = 3 } })
-- 데미지 규약과 태그는 EnemyCore.lua 맨 위를 본다.

local Core = require("Enemy/EnemyCore")

local CONFIG = {
    maxHealth = 3,
    walkSpeed = 350.0,
    detectionRadius = 30.0,
    loseRadius = 40.0,
    knockback = 7.0,

    preferMin = 6.0,        -- 대상이 이보다 가까우면 물러난다
    preferMax = 12.0,       -- 대상이 이보다 멀면 다가간다
    fireRange = 16.0,       -- 이 거리 안이면 쏠 수 있다
    aimTime = 0.8,          -- 조준 예고 시간: 이 동안 멈추고 방향을 고정한다
    recover = 0.4,
    cooldown = 2.0,
    retreatScale = 0.7,     -- 뒷걸음질 속도 비율

    boltSpeed = 9.0,
    boltRadius = 0.5,
    boltDamage = 1,
    boltLifetime = 2.5,
    shots = 1,              -- 한 번에 쏘는 발 수 (2 이상이면 부채꼴)
    spreadDegrees = 15.0,   -- 부채꼴 사이 각도

    aimMontage = nil,       -- 조준 시작 몽타주 (선택)
    fireSound = "Sounds/Weapons_Rifle_Noise-Exterior-Close_01.WAV",
    fireFx = nil,           -- 쏠 때 켤 파티클 컴포넌트 이름 (선택)
    deathShake = 0.1,
}

local state       -- "move" | "aim" | "recover" | "dead"
local stateTimer
local cooldownTimer
local aimDirection
local cfg

local function Enter(newState, duration)
    if newState ~= state then Core.Log("state " .. tostring(state) .. " -> " .. newState) end
    state = newState
    stateTimer = duration or 0.0
end

local function Rotate(direction, degrees)
    local r = math.rad(degrees)
    local c, s = math.cos(r), math.sin(r)
    return FVector(direction.x * c - direction.y * s, direction.x * s + direction.y * c, 0.0)
end

local function ShotDirections()
    local list = {}
    local n = math.max(1, math.floor(cfg.shots))
    for i = 1, n do
        list[i] = Rotate(aimDirection, (i - (n + 1) / 2) * cfg.spreadDegrees)
    end
    return list
end

local function StartAim(targetActor)
    Core.Stop()
    aimDirection = Core.DirectionTo(targetActor.Location)
    Core.FaceDirection(aimDirection)
    local length = cfg.boltSpeed * cfg.boltLifetime
    for _, direction in ipairs(ShotDirections()) do
        Core.ShowLineTelegraph(obj.Location + direction * 1.0, direction, math.min(length, cfg.fireRange),
            cfg.boltRadius * 2.0, cfg.aimTime, Core.COLOR_WARN)
    end
    Core.Anim("IsAttacking")
    Core.PlayMontage(cfg.aimMontage)
    Enter("aim", cfg.aimTime)
end

local function Fire()
    for _, direction in ipairs(ShotDirections()) do
        Core.FireGroundProjectile({
            from = obj.Location + direction * 1.0,
            direction = direction,
            speed = cfg.boltSpeed,
            radius = cfg.boltRadius,
            damage = cfg.boltDamage,
            lifetime = cfg.boltLifetime,
        })
    end
    Core.PlaySound(cfg.fireSound, obj.Location, 0.6, 1.4)
    Core.ActivateFx(cfg.fireFx)
    cooldownTimer = cfg.cooldown
    Enter("recover", cfg.recover)
end

local function Reset()
    cfg = Core.Setup(CONFIG, {
        onStagger = function()
            -- 경직이 걸리면 조준이 끊긴다
            if state == "aim" then Enter("recover", cfg.recover) end
        end,
        onDeath = function() Enter("dead") end,
    })
    cooldownTimer = cfg.cooldown * 0.5
    aimDirection = nil
    Enter("move")
end

-- ---------- 엔진 콜백 ----------

function BeginPlay()
    Reset()
end

function OnReload()
    Reset()
end

function Tick(dt)
    Core.Tick(dt) -- 쏜 구체는 죽은 뒤에도 정리될 때까지 움직인다
    if state == "dead" then return end
    cooldownTimer = math.max(0.0, cooldownTimer - dt)
    stateTimer = stateTimer - dt
    if Core.IsStunned() then
        if state == "aim" then Enter("recover", cfg.recover) end
        return
    end

    if state == "aim" then
        if stateTimer <= 0.0 then Fire() end
        return
    end
    if state == "recover" then
        if stateTimer <= 0.0 then Enter("move") end
        return
    end

    local targetActor = Core.UpdateTarget(dt)
    if not targetActor then
        Core.Stop()
        return
    end

    local distance = Core.DistanceTo(targetActor)
    local toTarget = Core.DirectionTo(targetActor.Location)
    if cooldownTimer <= 0.0 and distance <= cfg.fireRange and distance >= cfg.preferMin * 0.5 then
        StartAim(targetActor)
    elseif distance < cfg.preferMin then
        Core.FaceDirection(toTarget)
        Core.MoveInDirection(toTarget * -1.0, cfg.retreatScale)
    elseif distance > cfg.preferMax then
        Core.MoveToward(targetActor.Location)
    else
        Core.FaceDirection(toTarget)
        Core.Stop()
    end
end

-- ---------- 메시지 (EnemyCore 규약) ----------

function OnDamage(amount, instigator, direction)
    return Core.ApplyDamage(amount, instigator, direction)
end

function IsDead()
    return Core.IsDead()
end

function OnHit(other)
    Core.HandleHit(other)
end
