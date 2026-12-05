-- 근접 적 공통 두뇌: 대상 탐색 → 추적 → 근접 공격 어빌리티(예고 후 휘두르기) → 경직, 맞으면 밀려나고 체력이 0이면 래그돌.
-- windup을 공격 애니메이션의 "타격 프레임"까지의 시간으로 맞추면 판정·이펙트가 애니메이션과 맞아떨어진다.
--
-- GAS: 공격은 Ability.Attack.Melee 어빌리티다 (State.Attacking을 붙이고, 쿨다운은 휘두르는 순간 건다).
--   예고 중에 경직(State.Stunned)되면 어빌리티가 취소되고 recover초 동안 State.Recovering으로 멈춘다.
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

local Ability = require("GAS/Ability")
local Core = require("Enemy/EnemyCore")

local DEFAULTS = {
    animLock = true,            -- 공격·피격 애니메이션 중엔 이동·회전하지 않는다 (EnemyCore)
    requireSight = true,        -- 벽 너머의 플레이어는 못 본다. 맞거나 가까우면 알아채고, 놓치면 마지막 본 곳으로 간다 (EnemyCore)
    surroundAngle = 50.0,       -- 여러 마리가 한 줄로 오지 않게, 적마다 이 각도 안에서 다른 쪽으로 돌아 들어온다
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

    local cfg

    -- ---------- 어빌리티: 근접 공격 ----------
    -- 예고(windup) → 예고했던 자리를 판정(swing, 쿨다운 시작) → 멈춤(recover) → 끝
    local MeleeAttack = Ability.Define({
        name = "EnemyMelee",
        tags = { "Ability.Attack.Melee" },
        activationBlocked = { "State.Dead", "State.Stunned", "State.Recovering" },
        activationOwnedTags = { "State.Attacking" },
        cancelOnTags = { "State.Stunned", "State.Dead" },
        cooldown = function() return cfg.cooldown end,
        autoCommit = false, -- 쿨다운은 휘두르는 순간부터 (예고 중에 끊기면 쿨다운 없음)

        OnActivate = function(self, targetActor)
            Core.FaceLocation(targetActor.Location)
            Core.Stop()
            local direction = Core.Horizontal(obj:GetForwardVector()):Normalize()
            local center = obj.Location + direction * cfg.attackReach
            self.data.phase = "windup"

            Core.ShowTelegraph(center, cfg.attackRadius, cfg.windup)
            Core.Anim("IsAttacking")
            Core.PlayMontage(cfg.attackMontage)
            if cfg.windupParticle then
                local offset = cfg.windupOffset or { 0.6, 0.0, 0.0 }
                local right = FVector(-direction.y, direction.x, 0.0)
                local at = obj.Location + direction * offset[1] + right * (offset[2] or 0.0)
                    + FVector(0.0, 0.0, offset[3] or 0.0)
                Core.SpawnFx(cfg.windupParticle, at, direction, cfg.windupLifetime)
            end

            self:Delay(cfg.windup, function()
                -- 예고했던 자리를 그대로 때린다 (예고 중에 빠져나가면 피할 수 있다)
                self.data.phase = "recover"
                self:Commit()
                local hit = Core.DamageInRadius(center, cfg.attackRadius, cfg.targetTag, cfg.damage, obj)
                Core.PlaySound(cfg.swingSound, center)
                Core.ActivateFx(cfg.swingFx)
                local ground = Core.GroundAt(center)
                Core.SpawnFx(cfg.swingParticle, FVector(center.x, center.y, ground.z + cfg.swingHeight), direction, 2.0)
                for _, actor in ipairs(hit) do
                    Core.SpawnFx(cfg.impactParticle, actor.Location, direction, 1.5)
                end
                Core.Shake(cfg.swingShake)
                self:Delay(cfg.recover, function() self:End() end)
            end)
        end,

        OnEnd = function(self, cancelled)
            -- 예고 중에 경직으로 끊기면 잠시 멈춘다
            if cancelled and self.data.phase == "windup" and not Core.IsDead() then
                Core.Recover(cfg.recover)
            end
        end,
    })

    -- 적마다 고정된 접근 각도 (-1~1). 멀리서는 대상의 옆쪽으로 돌아 들어와 둘러싼다
    local surroundSide = 0.0

    local function Reset()
        cfg = Core.Setup(CONFIG)
        surroundSide = ((obj.UUID * 7919) % 200) / 100.0 - 1.0
        Core.GetAbilitySystem():GiveAbility(MeleeAttack)
    end

    -- ---------- 엔진 콜백 ----------

    function BeginPlay()
        Reset()
    end

    function OnReload()
        Reset()
    end

    local function Approach(targetActor, dt)
        local distance = Core.DistanceTo(targetActor)
        local seen = Core.CanSee(targetActor)
        if not seen then
            -- 안 보이면 마지막으로 본 곳으로 (경로 이동 또는 벽 피하기)
            Core.ChaseTo(Core.LastSeenLocation() or targetActor.Location, dt, false)
            return
        end
        local goal = targetActor.Location
        if distance > cfg.attackRange * 2.5 then
            local fromTarget = Core.Horizontal(obj.Location - targetActor.Location):Normalize()
            local offset = Core.Rotate2D(fromTarget, surroundSide * cfg.surroundAngle)
            goal = targetActor.Location + offset * (cfg.attackRange * 0.8)
        end
        -- 보이고 가까우면 경로 없이 곧장, 멀면 경로 이동
        Core.ChaseTo(goal, dt, distance < 8.0)
    end

    function Tick(dt)
        Core.Tick(dt)
        if Core.IsBusy() then return end -- 죽음·경직·멈춤·공격 중

        local targetActor = Core.UpdateTarget(dt)
        if not targetActor then
            Core.Stop()
            return
        end
        if Core.DistanceTo(targetActor) <= cfg.attackRange and Core.CanSee(targetActor) then
            if not Core.GetAbilitySystem():TryActivate("Ability.Attack.Melee", targetActor) then
                Core.FaceLocation(targetActor.Location) -- 쿨다운 중
                Core.Stop()
            end
        else
            Approach(targetActor, dt)
        end
    end

    -- GetAbilitySystem / OnDamage / IsDead / Heal / OnHit 메시지 (EnemyCore.InstallMessages)
    Core.InstallMessages()
end
