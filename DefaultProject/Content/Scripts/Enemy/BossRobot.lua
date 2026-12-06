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
-- 데미지 규약과 태그는 GAS/Combat.lua, EnemyCore.lua 맨 위를 본다.
--
-- GAS 구성:
--   어트리뷰트  Combat.Set + WindupScale(예고 시간 배율), CooldownScale(패턴 간격 배율)
--   어빌리티    Ability.Boss.Intro / Ability.Boss.PhaseShift  등장·전환 연출 (State.Invulnerable)
--               Ability.Boss.Pattern.Slam / .Charge / .Barrage  패턴. 포격은 Boss.Phase2 태그가 있어야 발동
--   이펙트      GE_BossPhase2 (무한): Boss.Phase2 태그, MoveSpeed ×1.3, WindupScale ×0.75, CooldownScale ×0.7
--               GE_BossChargeSpeed: 돌진 중 MoveSpeed를 chargeSpeed로 덮는다 (State.SuperArmor로 경직 면역)
--               GE_BossPatternCooldown: 패턴 사이 간격 (Cooldown.Boss.Pattern)
--   예고 중(내려찍기·돌진 준비)에 경직되면 그 패턴이 취소되고 잠시 멈춘다(State.Recovering).

local Attributes = require("GAS/Attributes")
local Effect = require("GAS/Effect")
local Ability = require("GAS/Ability")
local Combat = require("GAS/Combat")
local Core = require("Enemy/EnemyCore")
Core.ALLOW_SHAKE = true -- 일반 몹은 화면을 흔들지 않는다. 보스는 흔든다

local CONFIG = {
    maxHealth = 40,
    mechaDamageTaken = 1.0,     -- 메카 피해 배율 (잡몹 기본 4에서 보스는 그대로)
    walkSpeed = 300.0,
    detectionRadius = 30.0,     -- 이 안에 플레이어가 들어오면 등장 연출을 시작한다
    loseRadius = 80.0,
    ignoreAlerts = true,        -- 총소리·다른 적의 경보로 등장 연출이 먼저 시작되지 않게 한다 (EnemyCore)
    noticeWhenSeen = false,     -- 화면에 보였다고 등장 연출이 먼저 시작되지 않게 한다 (EnemyCore)
    countKill = false,
    healthKey = "BossHealth",
    poise = 4,                  -- 누적 피해가 이를 넘으면 경직
    hitStun = 0.3,
    knockback = 1.5,
    deathLifeSpan = 10.0,
    hitShake = 0.12,
    deathShake = 0.8,
    deathHitStop = 0.25,
    -- 맞을 때 연출 (EnemyCore): 금속 불꽃, 짧은 히트스톱, 묵직한 금속음
    hitParticle = "Particles/BulletHitMech.particle",
    hitParticleExtra = { "Particles/EnemyWarriorImpact.particle", "Particles/HitParticles.particle" },
    hitParticleOffset = 0.5,
    hitHitStop = 0.045,
    hitHitStopCooldown = 0.18,
    hitHitStopBigDamage = 1.5,
    hitSound = { "Sounds/Enemy/HitArmorHeavy1.wav", "Sounds/Enemy/HitArmorHeavy2.wav" },
    hitVolume = 0.9,
    deathSound = "Sounds/Enemy/DeathBoss.wav",
    deathParticle = "Particles/EnemyRobotExplosion.particle",

    introTime = 1.5,            -- 등장 연출 (무적)
    patternCooldown = 1.2,      -- 패턴 사이 최소 간격 (2페이즈는 phase2CooldownScale 배)

    -- 내려찍기: 보스 주변 원형
    slamTrigger = 3.5,          -- 대상이 이 거리 안이면 내려찍기
    slamRadius = 4.0,
    slamWindup = 1.1,
    slamDamage = 2,
    slamRecover = 0.9,
    slamShake = 0.5,
    slamMechaStun = 1.3,        -- 내려찍기에 맞은 메카 기절 (초, Core.StunMecha)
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
    chargeMechaStun = 1.1,      -- 돌진에 치인 메카 기절 (초)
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
    impactSound = "Sounds/Enemy/HeavyImpact.wav",
    roarSound = "Sounds/Enemy/BossRoar.wav",           -- 등장·페이즈 전환
    chargeSound = "Sounds/Enemy/SwingMechArm.wav",     -- 돌진 시작
    waveFx = "Particles/EnemySpiderSlam.particle",   -- 바닥을 타고 가는 충격파가 지나가는 자리 (데칼 대신)
    waveFxInterval = 0.08,
    impactFx = nil,             -- 내려찍기·포격 착탄 때 켤 파티클 컴포넌트 이름
    roarFx = nil,               -- 등장·페이즈 전환 때 켤 파티클 컴포넌트 이름
}


-- ---------- GAS 정의 ----------

-- 보스 어트리뷰트: 공통 셋 + 예고 시간·패턴 간격 배율 (2페이즈 이펙트가 줄인다)
local BossSet = Attributes.Extend(Combat.Set, {
    WindupScale = { default = 1, min = 0.05 },
    CooldownScale = { default = 1, min = 0 },
})
CONFIG.attributeSet = BossSet

local cfg
local asc
local started       -- 등장 연출을 시작했는지
local lastPattern   -- 같은 패턴을 연달아 쓰지 않도록

local PATTERN_BLOCKED = { "State.Dead", "State.Stunned", "State.Recovering", "Cooldown.Boss.Pattern" }

local Phase2Effect = Effect.Infinite({
    name = "GE_BossPhase2",
    grantedTags = { "Boss.Phase2" },
    modifiers = {
        { attribute = "MoveSpeed", op = "Multiply", magnitude = function() return cfg.phase2SpeedScale end },
        { attribute = "WindupScale", op = "Multiply", magnitude = function() return cfg.phase2WindupScale end },
        { attribute = "CooldownScale", op = "Multiply", magnitude = function() return cfg.phase2CooldownScale end },
    },
})

local ChargeSpeedEffect = Effect.Infinite({
    name = "GE_BossChargeSpeed",
    grantedTags = { "State.SuperArmor" },
    modifiers = { { attribute = "MoveSpeed", op = "Override", magnitude = function() return cfg.chargeSpeed end } },
})

local PatternCooldown = Effect.Duration({
    name = "GE_BossPatternCooldown",
    duration = { setByCaller = "Duration", default = 1.0 },
    grantedTags = { "Cooldown.Boss.Pattern" },
})

local function IsPhase2()
    return asc:HasTag("Boss.Phase2")
end

local function Windup(seconds)
    return seconds * asc:Get("WindupScale", 1)
end

local function SetPatternCooldown(seconds)
    asc:RemoveEffectsByName(PatternCooldown.name)
    asc:ApplyEffectToSelf(PatternCooldown, { setByCaller = { Duration = seconds } })
end

-- 패턴이 끝난 뒤: seconds초 멈추고(State.Recovering), 패턴 간격(Cooldown.Boss.Pattern)을 건다
local function Recover(seconds)
    SetPatternCooldown(cfg.patternCooldown * asc:Get("CooldownScale", 1))
    Core.Recover(seconds)
end

-- 예고 중에 경직으로 패턴이 끊겼을 때 (페이즈 전환으로 끊긴 것은 빼고)
local function RecoverFromStagger()
    if not Core.IsDead() and asc:HasTag("State.Stunned") then
        Recover(cfg.hitStun + 0.4)
    end
end

local function Impact(center, radius, damage, shake, stun)
    for _, actor in ipairs(Core.DamageInRadius(center, radius, cfg.targetTag, damage, obj)) do
        Core.StunMecha(actor, stun)
    end
    Core.PlaySound(cfg.impactSound, center, 0.9, 0.95)
    Core.ActivateFx(cfg.impactFx)
    Core.Shake(shake)
end

local function Roar(pushPlayers)
    Core.Stop()
    Core.Shake(0.6)
    Core.ActivateFx(cfg.roarFx)
    Core.PlaySound(cfg.roarSound, obj.Location, 0.9, 1.1)
    Core.Anim("IsRaging")
    Core.PlayMontage(cfg.roarMontage)
    -- 밀쳐내는 범위는 데칼 대신 충격파 파티클로 보인다
    Core.SpawnFx("Particles/BoostShockwave.particle", Core.GroundAt(obj.Location) + FVector(0, 0, 0.3), nil, 2.0)
    if pushPlayers then
        for _, actor in ipairs(FindActorsInRadius(obj.Location, cfg.phaseShiftPushRadius, cfg.targetTag)) do
            local away = Core.Horizontal(actor.Location - obj.Location):Normalize()
            pcall(function() actor:Launch((away + FVector(0, 0, 0.5)):Normalize(), cfg.phaseShiftPush) end)
        end
    end
end

-- ---------- 어빌리티: 등장·페이즈 전환 ----------

local Intro = Ability.Define({
    name = "BossIntro",
    tags = { "Ability.Boss.Intro" },
    activationBlocked = { "State.Dead" },
    activationOwnedTags = { "State.Invulnerable" },
    cancelOnTags = { "State.Dead" },

    OnActivate = function(self)
        SetGameValue("BossActive", 1)
        SetGameValue("BossPhase", 1)
        Roar(false)
        self:Delay(cfg.introTime, function()
            Recover(0.3)
            self:End()
        end)
    end,
})

local PhaseShift = Ability.Define({
    name = "BossPhaseShift",
    tags = { "Ability.Boss.PhaseShift" },
    activationBlocked = { "State.Dead", "Boss.Phase2" },
    activationOwnedTags = { "State.Invulnerable" },
    cancelAbilitiesWithTags = { "Ability.Boss.Pattern" },
    cancelOnTags = { "State.Dead" },

    OnActivate = function(self)
        asc:ApplyEffectToSelf(Phase2Effect) -- 어빌리티가 끝나도 남는다
        SetGameValue("BossPhase", 2)
        Core.ClearProjectiles()
        Roar(true)
        self:Delay(cfg.phaseShiftTime, function()
            Recover(0.3)
            self:End()
        end)
    end,
})

-- ---------- 어빌리티: 내려찍기 (보스 주변 원형) ----------

local Slam = Ability.Define({
    name = "BossSlam",
    tags = { "Ability.Boss.Pattern.Slam" },
    activationBlocked = PATTERN_BLOCKED,
    cancelOnTags = { "State.Stunned", "State.Dead" },

    OnActivate = function(self)
        Core.Stop()
        local center = obj.Location
        local windup = Windup(cfg.slamWindup)
        Core.ShowTelegraph(center, cfg.slamRadius, windup)
        Core.Anim("IsAttacking")
        Core.PlayMontage(cfg.slamMontage)
        lastPattern = "slam"
        self.data.windup = true

        self:Delay(windup, function()
            self.data.windup = false
            Impact(center, cfg.slamRadius, cfg.slamDamage, cfg.slamShake, cfg.slamMechaStun)
            Core.HitStop(0.06)
            if IsPhase2() then
                for i = 1, cfg.slamWaveBolts do
                    local angle = 2.0 * math.pi * (i - 1) / cfg.slamWaveBolts
                    local direction = FVector(math.cos(angle), math.sin(angle), 0.0)
                    Core.FireGroundProjectile({
                        from = center + direction * cfg.slamRadius * 0.5,
                        direction = direction,
                        speed = cfg.slamWaveSpeed,
                        radius = 0.6,
                        damage = 1,
                        lifetime = 2.5,
                        color = Core.COLOR_DANGER,
                        decal = false, burst = cfg.waveFx, burstInterval = cfg.waveFxInterval, -- 바닥 데칼 대신 흙먼지가 지나간다
                    })
                end
            end
            Recover(cfg.slamRecover)
            self:End()
        end)
    end,

    OnEnd = function(self, cancelled)
        if cancelled and self.data.windup then RecoverFromStagger() end
    end,
})

-- ---------- 어빌리티: 돌진 (직선) ----------
-- 준비(예고) 중에는 경직으로 끊기고, 달리는 동안은 GE_BossChargeSpeed의 State.SuperArmor로 경직되지 않는다.

local Charge = Ability.Define({
    name = "BossCharge",
    tags = { "Ability.Boss.Pattern.Charge" },
    activationBlocked = PATTERN_BLOCKED,
    cancelOnTags = { "State.Stunned", "State.Dead" },

    OnActivate = function(self, targetActor)
        Core.Stop()
        local direction = Core.DirectionTo(targetActor.Location)
        Core.FaceDirection(direction, true)
        -- 대상 위치를 조금 지나칠 만큼만 달린다. 예고 길이와 실제 거리가 같다
        local metersPerSecond = cfg.chargeSpeed / 100.0
        local length = math.min(Core.DistanceTo(targetActor) + cfg.chargeOvershoot, metersPerSecond * cfg.chargeMaxTime)
        local chargeTime = length / metersPerSecond
        local windup = Windup(cfg.chargeWindup)
        Core.ShowLineTelegraph(obj.Location, direction, length, cfg.chargeHitRadius * 2.0, windup, Core.COLOR_DANGER)
        Core.PlayMontage(cfg.chargeMontage)
        Core.PlaySound(cfg.chargeSound, obj.Location, 1.0, 0.9)
        lastPattern = "charge"
        self.data.direction = direction
        self.data.phase = "windup"

        self:Delay(windup, function()
            self.data.phase = "charging"
            self.data.hits = {}
            self:ApplyEffectToSelf(ChargeSpeedEffect, { removeOnEnd = true })
            self:Delay(chargeTime, function()
                Core.Stop()
                Recover(cfg.chargeRecover)
                self:End()
            end)
        end)
    end,

    OnTick = function(self)
        if self.data.phase ~= "charging" then return end
        local direction = self.data.direction
        Core.FaceDirection(direction)
        Core.MoveInDirection(direction, 1.0)
        for _, actor in ipairs(Core.FindInCylinder(obj.Location, cfg.chargeHitRadius, cfg.targetTag)) do
            if not self.data.hits[actor.UUID] then
                self.data.hits[actor.UUID] = true
                if Combat.ApplyDamage(obj, actor, cfg.chargeDamage, direction) then
                    Core.StunMecha(actor, cfg.chargeMechaStun)
                    pcall(function() actor:Launch((direction + FVector(0, 0, 0.4)):Normalize(), 8.0) end)
                    Core.Shake(0.3)
                end
            end
        end
    end,

    OnEnd = function(self, cancelled)
        if cancelled and self.data.phase == "windup" then RecoverFromStagger() end
    end,
})

-- ---------- 어빌리티: 포격 (2페이즈만) ----------
-- 대상 위치와 그 주변에 원이 차례로 떨어진다. 경직되어도 끊기지 않는다.

local Barrage = Ability.Define({
    name = "BossBarrage",
    tags = { "Ability.Boss.Pattern.Barrage" },
    activationRequired = { "Boss.Phase2" },
    activationBlocked = PATTERN_BLOCKED,
    cancelOnTags = { "State.Dead" },

    OnActivate = function(self, targetActor)
        Core.Stop()
        Core.FaceLocation(targetActor.Location, true)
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
        self.data.strikes = strikes
        self.data.windup = windup
        Core.Anim("IsCasting")
        Core.PlayMontage(cfg.barrageMontage)
        lastPattern = "barrage"
    end,

    OnTick = function(self)
        local remaining = 0
        for _, strike in ipairs(self.data.strikes) do
            if not strike.shown and self.elapsed >= strike.showAt then
                strike.shown = true
                Core.ShowTelegraph(strike.position, cfg.barrageRadius, self.data.windup)
            end
            if not strike.done and self.elapsed >= strike.hitAt then
                strike.done = true
                Impact(strike.position, cfg.barrageRadius, cfg.barrageDamage, 0.2)
            end
            if not strike.done then remaining = remaining + 1 end
        end
        if remaining == 0 then
            Recover(cfg.barrageRecover)
            self:End()
        end
    end,
})

-- ---------- 패턴 선택 ----------

local function ChoosePattern(targetActor)
    if asc:HasTag("Cooldown.Boss.Pattern") then return false end
    local distance = Core.DistanceTo(targetActor)
    if distance <= cfg.slamTrigger then
        return asc:TryActivate("Ability.Boss.Pattern.Slam") ~= nil
    end
    if IsPhase2() and lastPattern ~= "barrage" and math.random() < 0.5
        and asc:TryActivate("Ability.Boss.Pattern.Barrage", targetActor) then
        return true
    end
    if distance >= cfg.chargeMin and distance <= cfg.chargeMax and lastPattern ~= "charge"
        and asc:TryActivate("Ability.Boss.Pattern.Charge", targetActor) then
        return true
    end
    if IsPhase2() and lastPattern ~= "barrage" and asc:TryActivate("Ability.Boss.Pattern.Barrage", targetActor) then
        return true
    end
    -- 고를 패턴이 없으면 잠시 걸어서 다가간 뒤 다시 고른다. 같은 패턴 금지도 이때 푼다.
    lastPattern = nil
    SetPatternCooldown(0.6)
    return false
end

-- ---------- 사망·리셋 ----------

local function OnBossDeath()
    SetGameValue("BossActive", 0)
    SetGameValue("BossDead", 1)
    for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
        actor:SendMessage("OnBossDead", obj)
    end
end

local function Reset()
    obj:AddTag("Boss")
    cfg = Core.Setup(CONFIG, {
        onDamaged = function()
            if not IsPhase2() and not Core.IsDead() and Core.GetHealthRatio() <= cfg.phase2Ratio then
                asc:TryActivate("Ability.Boss.PhaseShift")
            end
        end,
        onDeath = OnBossDeath,
    })
    asc = Core.GetAbilitySystem()
    for _, def in ipairs({ Intro, PhaseShift, Slam, Charge, Barrage }) do
        asc:GiveAbility(def)
    end
    started = false
    lastPattern = nil
    SetGameValue("BossDead", 0)
    SetGameValue("BossActive", 0)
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
    if Core.IsDead() then return end

    if not started then
        if Core.UpdateTarget(dt) then
            started = true
            asc:TryActivate("Ability.Boss.Intro")
        end
        return
    end
    if Core.IsBusy() then return end -- 경직·멈춤·연출·패턴 중

    local targetActor = Core.UpdateTarget(dt)
    if not targetActor then
        Core.Stop()
        return
    end
    if ChoosePattern(targetActor) then return end
    if Core.DistanceTo(targetActor) > cfg.slamTrigger * 0.8 then
        Core.MoveToward(targetActor.Location)
    else
        Core.FaceLocation(targetActor.Location)
        Core.Stop()
    end
end

-- GetAbilitySystem / OnDamage / IsDead / Heal / OnHit(돌진 중 부딪힌 총알 포함) 메시지
Core.InstallMessages()
