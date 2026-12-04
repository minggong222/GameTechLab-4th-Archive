-- 보스: 등장 → 1페이즈(내려찍기, 돌진) → 체력 50%에서 페이즈 전환 → 2페이즈(빨라지고 포격 추가, 내려찍기에 충격파).
-- 모든 패턴은 바닥 예고가 먼저 나오고, 예고가 끝나는 순간 그 자리를 판정한다 (예고 중에 빠지면 피할 수 있다).
-- 경직 저항(poise)이 있어서 몇 번 맞아야 경직된다. 예고 중에 경직되면 그 패턴이 끊긴다. 돌진 중에는 경직되지 않는다.
--
-- Character 액터에 ScriptComponent로 붙인다. 외형은 에디터에서 메시를 지정하고 크기만 키운다.
-- 신호 (게임 흐름 담당과의 약속):
--   GetGameValue("BossActive")  등장하면 1, 죽으면 0
--   GetGameValue("BossHealth")  체력 비율 0~1 (체력바용)
--   GetGameValue("BossPhase")   1 또는 2
--   GetGameValue("BossDead")    죽으면 1
--   죽을 때 "GameFlow" 태그가 붙은 액터마다 SendMessage("OnBossDead", boss)를 보낸다.
-- 데미지 규약과 태그는 EnemyCore.lua 맨 위를 본다.

local Core = require("Enemy/EnemyCore")

local CONFIG = {
    maxHealth = 40,
    walkSpeed = 300.0,
    detectionRadius = 30.0,     -- 이 안에 플레이어가 들어오면 등장 연출을 시작한다
    loseRadius = 80.0,
    countKill = false,
    healthKey = "BossHealth",
    poise = 4,                  -- 누적 피해가 이를 넘으면 경직
    hitStun = 0.3,
    knockback = 1.5,
    deathLifeSpan = 10.0,
    hitShake = 0.05,
    deathShake = 0.8,
    deathHitStop = 0.25,

    introTime = 1.5,            -- 등장 연출 (무적)
    patternCooldown = 1.2,      -- 패턴 사이 최소 간격 (2페이즈는 phase2CooldownScale 배)

    -- 내려찍기: 보스 주변 원형
    slamTrigger = 3.5,          -- 대상이 이 거리 안이면 내려찍기
    slamRadius = 4.0,
    slamWindup = 1.1,
    slamDamage = 2,
    slamRecover = 0.9,
    slamShake = 0.5,
    slamWaveBolts = 8,          -- 2페이즈 내려찍기에서 사방으로 나가는 충격파 수
    slamWaveSpeed = 7.0,

    -- 돌진: 직선
    chargeMin = 5.0,            -- 대상이 이보다 멀면 돌진할 수 있다
    chargeMax = 16.0,
    chargeWindup = 1.0,
    chargeSpeed = 1400.0,       -- 돌진 중 MaxWalkSpeed (cm/s)
    chargeOvershoot = 3.0,      -- 대상 위치보다 이만큼 더 달린다
    chargeMaxTime = 1.4,        -- 돌진 최대 시간 (초)
    chargeHitRadius = 1.6,
    chargeDamage = 2,
    chargeRecover = 1.0,

    -- 포격 (2페이즈만): 대상 위치와 그 주변에 원이 차례로 떨어진다
    barrageCount = 5,
    barrageRadius = 2.2,
    barrageSpread = 4.0,
    barrageWindup = 1.2,
    barrageInterval = 0.25,
    barrageDamage = 2,
    barrageRecover = 0.8,

    -- 페이즈 전환
    phase2Ratio = 0.5,
    phaseShiftTime = 2.0,       -- 전환 연출 (무적)
    phaseShiftPushRadius = 6.0, -- 이 안의 플레이어를 밀어낸다
    phaseShiftPush = 9.0,
    phase2SpeedScale = 1.3,
    phase2WindupScale = 0.75,
    phase2CooldownScale = 0.7,

    -- 연출 경로 (선택)
    slamMontage = nil,
    chargeMontage = nil,
    barrageMontage = nil,
    roarMontage = nil,
    impactSound = "Sounds/Weapons_Rifle_Noise-Exterior-Close_01.WAV",
    impactFx = nil,             -- 내려찍기·포격 착탄 때 켤 파티클 컴포넌트 이름
    roarFx = nil,               -- 등장·페이즈 전환 때 켤 파티클 컴포넌트 이름
}

local cfg
local state, stateTimer
local phase
local cooldownTimer
local lastPattern
local slamCenter
local chargeDirection, chargeHits, chargeTime
local barrage -- { strikes = { {position, showAt, hitAt, shown, done} }, elapsed }

local function Enter(newState, duration)
    if newState ~= state then Core.Log("state " .. tostring(state) .. " -> " .. newState) end
    state = newState
    stateTimer = duration or 0.0
end

local function Windup(seconds)
    return phase == 2 and seconds * cfg.phase2WindupScale or seconds
end

local function WalkSpeed()
    return phase == 2 and cfg.walkSpeed * cfg.phase2SpeedScale or cfg.walkSpeed
end

local function Recover(seconds)
    Core.SetWalkSpeed(WalkSpeed())
    cooldownTimer = phase == 2 and cfg.patternCooldown * cfg.phase2CooldownScale or cfg.patternCooldown
    Enter("recover", seconds)
end

local function Impact(center, radius, damage, shake)
    Core.DamageInRadius(center, radius, cfg.targetTag, damage, obj)
    Core.SpawnGroundDecal(center, radius, 0.4, Core.COLOR_DANGER, Core.RING_TEXTURE, { 0.0, 0.02, 0.1, 0.28 })
    Core.PlaySound(cfg.impactSound, center, 0.9, 0.6)
    Core.ActivateFx(cfg.impactFx)
    Core.Shake(shake)
end

-- ---------- 패턴: 내려찍기 ----------

local function StartSlam()
    Core.Stop()
    slamCenter = obj.Location
    Core.ShowTelegraph(slamCenter, cfg.slamRadius, Windup(cfg.slamWindup))
    Core.Anim("IsAttacking")
    Core.PlayMontage(cfg.slamMontage)
    lastPattern = "slam"
    Enter("slam", Windup(cfg.slamWindup))
end

local function ResolveSlam()
    Impact(slamCenter, cfg.slamRadius, cfg.slamDamage, cfg.slamShake)
    Core.HitStop(0.06)
    if phase == 2 then
        for i = 1, cfg.slamWaveBolts do
            local angle = 2.0 * math.pi * (i - 1) / cfg.slamWaveBolts
            local direction = FVector(math.cos(angle), math.sin(angle), 0.0)
            Core.FireGroundProjectile({
                from = slamCenter + direction * cfg.slamRadius * 0.5,
                direction = direction,
                speed = cfg.slamWaveSpeed,
                radius = 0.6,
                damage = 1,
                lifetime = 2.5,
                color = Core.COLOR_DANGER,
            })
        end
    end
    Recover(cfg.slamRecover)
end

-- ---------- 패턴: 돌진 ----------

local function StartCharge(targetActor)
    Core.Stop()
    chargeDirection = Core.DirectionTo(targetActor.Location)
    Core.FaceDirection(chargeDirection)
    -- 대상 위치를 조금 지나칠 만큼만 달린다. 예고 길이와 실제 거리가 같다
    local metersPerSecond = cfg.chargeSpeed / 100.0
    local length = math.min(Core.DistanceTo(targetActor) + cfg.chargeOvershoot, metersPerSecond * cfg.chargeMaxTime)
    chargeTime = length / metersPerSecond
    Core.ShowLineTelegraph(obj.Location, chargeDirection, length, cfg.chargeHitRadius * 2.0, Windup(cfg.chargeWindup),
        Core.COLOR_DANGER)
    Core.PlayMontage(cfg.chargeMontage)
    lastPattern = "charge"
    Enter("chargeWindup", Windup(cfg.chargeWindup))
end

local function StartCharging()
    chargeHits = {}
    Core.SetWalkSpeed(cfg.chargeSpeed)
    Enter("charging", chargeTime)
end

local function UpdateCharging()
    Core.FaceDirection(chargeDirection)
    Core.MoveInDirection(chargeDirection, 1.0)
    for _, actor in ipairs(Core.FindInCylinder(obj.Location, cfg.chargeHitRadius, cfg.targetTag)) do
        if not chargeHits[actor.UUID] then
            chargeHits[actor.UUID] = true
            if actor:SendMessage("OnDamage", cfg.chargeDamage, obj, chargeDirection) then
                pcall(function() actor:Launch((chargeDirection + FVector(0, 0, 0.4)):Normalize(), 8.0) end)
                Core.Shake(0.3)
            end
        end
    end
end

-- ---------- 패턴: 포격 ----------

local function StartBarrage(targetActor)
    Core.Stop()
    Core.FaceLocation(targetActor.Location)
    local windup = Windup(cfg.barrageWindup)
    local strikes = {}
    for i = 1, cfg.barrageCount do
        local position = targetActor.Location
        if i > 1 then
            local angle = math.random() * 2.0 * math.pi
            local distance = cfg.barrageSpread * (0.4 + 0.6 * math.random())
            position = position + FVector(math.cos(angle) * distance, math.sin(angle) * distance, 0.0)
        end
        local showAt = (i - 1) * cfg.barrageInterval
        strikes[i] = { position = position, showAt = showAt, hitAt = showAt + windup, shown = false, done = false }
    end
    barrage = { strikes = strikes, elapsed = 0.0, windup = windup }
    Core.Anim("IsCasting")
    Core.PlayMontage(cfg.barrageMontage)
    lastPattern = "barrage"
    Enter("barrage")
end

local function UpdateBarrage(dt)
    barrage.elapsed = barrage.elapsed + dt
    local remaining = 0
    for _, strike in ipairs(barrage.strikes) do
        if not strike.shown and barrage.elapsed >= strike.showAt then
            strike.shown = true
            Core.ShowTelegraph(strike.position, cfg.barrageRadius, barrage.windup)
        end
        if not strike.done and barrage.elapsed >= strike.hitAt then
            strike.done = true
            Impact(strike.position, cfg.barrageRadius, cfg.barrageDamage, 0.2)
        end
        if not strike.done then remaining = remaining + 1 end
    end
    if remaining == 0 then
        barrage = nil
        Recover(cfg.barrageRecover)
    end
end

-- ---------- 등장·페이즈 전환·사망 ----------

local function Roar(pushPlayers)
    Core.Stop()
    Core.Shake(0.6)
    Core.ActivateFx(cfg.roarFx)
    Core.Anim("IsRaging")
    Core.PlayMontage(cfg.roarMontage)
    for i = 1, 3 do
        Core.SpawnGroundDecal(obj.Location, cfg.phaseShiftPushRadius * i / 3, 0.9, Core.COLOR_WARN, Core.RING_TEXTURE,
            { 0.15 * (i - 1), 0.05, 0.3, 0.3 })
    end
    if pushPlayers then
        for _, actor in ipairs(FindActorsInRadius(obj.Location, cfg.phaseShiftPushRadius, cfg.targetTag)) do
            local away = Core.Horizontal(actor.Location - obj.Location):Normalize()
            pcall(function() actor:Launch((away + FVector(0, 0, 0.5)):Normalize(), cfg.phaseShiftPush) end)
        end
    end
end

local function StartIntro()
    Core.SetInvulnerable(true)
    SetGameValue("BossActive", 1)
    SetGameValue("BossPhase", 1)
    Roar(false)
    Enter("intro", cfg.introTime)
end

local function StartPhaseShift()
    phase = 2
    SetGameValue("BossPhase", 2)
    barrage = nil
    Core.ClearProjectiles()
    Core.SetInvulnerable(true)
    Core.SetWalkSpeed(WalkSpeed())
    Roar(true)
    Enter("phaseShift", cfg.phaseShiftTime)
end

local function OnBossDeath()
    barrage = nil
    Enter("dead")
    SetGameValue("BossActive", 0)
    SetGameValue("BossDead", 1)
    for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
        actor:SendMessage("OnBossDead", obj)
    end
end

-- ---------- 패턴 선택 ----------

local function ChoosePattern(targetActor)
    local distance = Core.DistanceTo(targetActor)
    if distance <= cfg.slamTrigger then
        StartSlam()
        return true
    end
    if phase == 2 and lastPattern ~= "barrage" and math.random() < 0.5 then
        StartBarrage(targetActor)
        return true
    end
    if distance >= cfg.chargeMin and distance <= cfg.chargeMax and lastPattern ~= "charge" then
        StartCharge(targetActor)
        return true
    end
    if phase == 2 and lastPattern ~= "barrage" then
        StartBarrage(targetActor)
        return true
    end
    -- 고를 패턴이 없으면 잠시 걸어서 다가간 뒤 다시 고른다. 같은 패턴 금지도 이때 푼다.
    lastPattern = nil
    cooldownTimer = 0.6
    return false
end

local function Reset()
    phase = 1
    cfg = Core.Setup(CONFIG, {
        onDamaged = function()
            if phase == 1 and not Core.IsDead() and Core.GetHealthRatio() <= cfg.phase2Ratio then
                StartPhaseShift()
            end
        end,
        onStagger = function()
            -- 예고 중에 경직되면 그 패턴이 끊긴다. 돌진·포격 중에는 끊기지 않는다.
            if state == "slam" or state == "chargeWindup" then Recover(cfg.hitStun + 0.4) end
        end,
        onDeath = OnBossDeath,
    })
    cooldownTimer = 0.0
    lastPattern = nil
    barrage = nil
    SetGameValue("BossDead", 0)
    SetGameValue("BossActive", 0)
    Enter("idle")
end

-- ---------- 엔진 콜백 ----------

function BeginPlay()
    Reset()
end

function OnReload()
    Reset()
end

function Tick(dt)
    Core.Tick(dt)
    if state == "dead" then return end
    stateTimer = stateTimer - dt
    cooldownTimer = math.max(0.0, cooldownTimer - dt)

    if state == "idle" then
        if Core.UpdateTarget(dt) then StartIntro() end
        return
    end
    if state == "intro" or state == "phaseShift" then
        if stateTimer <= 0.0 then
            Core.SetInvulnerable(false)
            Recover(0.3)
        end
        return
    end
    if state == "slam" then
        if stateTimer <= 0.0 then ResolveSlam() end
        return
    end
    if state == "chargeWindup" then
        if stateTimer <= 0.0 then StartCharging() end
        return
    end
    if state == "charging" then
        UpdateCharging()
        if stateTimer <= 0.0 then
            Core.Stop()
            Recover(cfg.chargeRecover)
        end
        return
    end
    if state == "barrage" then
        UpdateBarrage(dt)
        return
    end
    if state == "recover" then
        if stateTimer <= 0.0 then Enter("chase") end
        return
    end

    -- chase
    if Core.IsStunned() then return end
    local targetActor = Core.UpdateTarget(dt)
    if not targetActor then
        Core.Stop()
        return
    end
    if cooldownTimer <= 0.0 and ChoosePattern(targetActor) then return end
    if Core.DistanceTo(targetActor) > cfg.slamTrigger * 0.8 then
        Core.MoveToward(targetActor.Location)
    else
        Core.FaceLocation(targetActor.Location)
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
    -- 돌진 중 부딪힌 총알도 피해로 받는다
    Core.HandleHit(other)
end
