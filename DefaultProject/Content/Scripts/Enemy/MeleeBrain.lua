-- 근접 적 공통 두뇌: 대상 탐색 → 추적 → 예고 후 휘두르기 → 경직, 맞으면 밀려나고 체력이 0이면 래그돌.
-- windup을 공격 애니메이션의 "타격 프레임"까지의 시간으로 맞추면 판정·이펙트가 애니메이션과 맞아떨어진다.
--
-- 사용 (적 스크립트 한 줄):
--   require("Enemy/MeleeBrain")({ maxHealth = 5, windup = 1.0, swingParticle = "Particles/X.particle", ... })
-- require는 부른 스크립트의 environment에서 실행되므로, 이 함수가 정의하는 BeginPlay·Tick 등은 그 스크립트의 콜백이 된다.
--
-- 파티클 (모두 선택, Particles/*.particle 경로):
--   windupParticle  예고 시작 때 몸 앞 windupOffset {앞, 오른쪽, 위} 위치에서 (기 모으기 등)
--   swingParticle   타격 순간 타격 중심(바닥 높이 + swingHeight)에서, 공격 방향을 바라본다
--   impactParticle  맞은 대상 몸에서
--   deathParticle   죽을 때 몸에서 (EnemyCore)

local Core = require("Enemy/EnemyCore")

local DEFAULTS = {
    maxHealth = 5,
    walkSpeed = 400.0,
    detectionRadius = 25.0,
    loseRadius = 35.0,

    attackRange = 1.6,      -- 대상이 이 거리 안이면 공격을 시작한다
    attackReach = 1.0,      -- 몸 앞 이 거리 지점을 중심으로
    attackRadius = 1.0,     -- 이 반경 안을 때린다
    windup = 0.6,           -- 예고 시간: 이 동안 방향을 고정하고 멈춘다 (피할 수 있는 시간)
    recover = 0.5,          -- 휘두른 뒤 멈춰 있는 시간
    cooldown = 1.2,         -- 다음 공격까지 최소 간격
    damage = 1,

    attackMontage = nil,    -- 공격 몽타주 경로 (선택). 예고가 시작될 때 재생한다
    hitMontage = nil,
    swingSound = nil,       -- 휘두를 때 사운드 경로 (선택)
    swingFx = nil,          -- 휘두를 때 켤 파티클 컴포넌트 이름 (선택)
    swingShake = 0.0,       -- 휘두를 때 카메라 흔들림 (무거운 공격)
    windupParticle = nil,
    windupOffset = nil,
    windupLifetime = 1.5,
    swingParticle = nil,
    swingHeight = 0.6,
    impactParticle = nil,
    hitShake = 0.0,
    deathShake = 0.15,
}

return function(config)
    local CONFIG = {}
    for k, v in pairs(DEFAULTS) do CONFIG[k] = v end
    for k, v in pairs(config or {}) do CONFIG[k] = v end

    local state       -- "chase" | "windup" | "recover" | "dead"
    local stateTimer
    local cooldownTimer
    local attackCenter
    local attackDirection
    local cfg

    local function Enter(newState, duration)
        if newState ~= state then Core.Log("state " .. tostring(state) .. " -> " .. newState) end
        state = newState
        stateTimer = duration or 0.0
    end

    local function Offset(offset)
        local forward = attackDirection
        local right = FVector(-forward.y, forward.x, 0.0)
        return obj.Location + forward * offset[1] + right * (offset[2] or 0.0) + FVector(0.0, 0.0, offset[3] or 0.0)
    end

    local function StartAttack(targetActor)
        Core.FaceLocation(targetActor.Location)
        Core.Stop()
        attackDirection = Core.Horizontal(obj:GetForwardVector()):Normalize()
        attackCenter = obj.Location + attackDirection * cfg.attackReach
        Core.ShowTelegraph(attackCenter, cfg.attackRadius, cfg.windup)
        Core.Anim("IsAttacking")
        Core.PlayMontage(cfg.attackMontage)
        if cfg.windupParticle then
            Core.SpawnFx(cfg.windupParticle, Offset(cfg.windupOffset or { 0.6, 0.0, 0.0 }), attackDirection,
                cfg.windupLifetime)
        end
        Enter("windup", cfg.windup)
    end

    local function Swing()
        -- 예고했던 자리를 그대로 때린다 (예고 중에 빠져나가면 피할 수 있다)
        local hit = Core.DamageInRadius(attackCenter, cfg.attackRadius, cfg.targetTag, cfg.damage, obj)
        Core.PlaySound(cfg.swingSound, attackCenter)
        Core.ActivateFx(cfg.swingFx)
        local ground = Core.GroundAt(attackCenter)
        Core.SpawnFx(cfg.swingParticle, FVector(attackCenter.x, attackCenter.y, ground.z + cfg.swingHeight),
            attackDirection, 2.0)
        for _, actor in ipairs(hit) do
            Core.SpawnFx(cfg.impactParticle, actor.Location, attackDirection, 1.5)
        end
        Core.Shake(cfg.swingShake)
        cooldownTimer = cfg.cooldown
        Enter("recover", cfg.recover)
    end

    local function Reset()
        cfg = Core.Setup(CONFIG, {
            onStagger = function()
                -- 경직이 걸리면 휘두르던 공격이 끊긴다
                if state == "windup" then Enter("recover", cfg.recover) end
            end,
            onDeath = function()
                Enter("dead")
            end,
        })
        cooldownTimer = 0.0
        attackCenter = nil
        Enter("chase")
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
        cooldownTimer = math.max(0.0, cooldownTimer - dt)
        stateTimer = stateTimer - dt

        if state == "windup" then
            if Core.IsStunned() then return end
            if stateTimer <= 0.0 then Swing() end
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
        if Core.DistanceTo(targetActor) <= cfg.attackRange then
            if cooldownTimer <= 0.0 then
                StartAttack(targetActor)
            else
                Core.FaceLocation(targetActor.Location)
                Core.Stop()
            end
        else
            Core.MoveToward(targetActor.Location)
        end
    end

    -- ---------- 메시지 (EnemyCore 규약) ----------

    function OnDamage(amount, instigator, direction)
        return Core.ApplyDamage(amount, instigator, direction)
    end

    function IsDead()
        return Core.IsDead()
    end

    -- 기존 C++ 총알이 캡슐에 부딪히면 피해로 바꾼다
    function OnHit(other)
        Core.HandleHit(other)
    end
end
