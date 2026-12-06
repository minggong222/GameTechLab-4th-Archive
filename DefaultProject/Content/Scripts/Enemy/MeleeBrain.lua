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
    surroundRadius = 10.0,      -- 대상이 이 거리 안이면 대상 주변에 자기 자리를 맡아 둘러싸고 때린다 (아래 "포위")
    maxHealth = 5,
    walkSpeed = 400.0,
    detectionRadius = 35.0,     -- 보이면 이 거리에서 알아챈다 (맞거나 경보를 받으면 더 멀리서도: EnemyCore aggro)
    loseRadius = 45.0,

    attackRange = 1.6,      -- 대상이 이 거리 안이면 공격을 시작한다
    attackReach = 1.0,      -- 몸 앞 이 거리 지점을 중심으로
    attackRadius = 1.0,     -- 이 반경 안을 때린다
    windup = 0.6,           -- 예고 시간: 이 동안 방향을 고정하고 멈춘다 (피할 수 있는 시간)
    recover = 0.5,          -- 휘두른 뒤 멈춰 있는 시간
    cooldown = 1.2,         -- 다음 공격까지 최소 간격
    damage = 1,

    attackMontage = nil,    -- 공격 몽타주 경로 (선택). 예고가 시작될 때 재생한다
    hitMontage = nil,
    swingSound = nil,       -- 휘두를 때(판정 순간) 사운드 경로 또는 목록 (선택)
    swingVolume = 0.9,
    swingSoundLead = 0.0,   -- 휘두르는 바람 소리는 가장 큰 순간이 파일 중간에 있으므로 타격보다 이만큼(초) 먼저 튼다.
                            -- 0이면 타격 순간에 튼다 (바닥 찍는 소리처럼 처음이 가장 큰 소리)
    windupSound = nil,      -- 예고가 시작될 때 사운드 경로 또는 목록 (선택, 기합·울음소리)
    windupVolume = 0.8,
    impactSound = nil,      -- 공격이 대상에 맞았을 때 사운드 (선택)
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
            Core.FaceLocation(targetActor.Location, true) -- 공격 시작: 한 번에 돌린다
            Core.Stop()
            local direction = Core.Horizontal(obj:GetForwardVector()):Normalize()
            local center = obj.Location + direction * cfg.attackReach
            self.data.phase = "windup"

            Core.ShowTelegraph(center, cfg.attackRadius, cfg.windup)
            Core.Anim("IsAttacking")
            Core.PlayMontage(cfg.attackMontage)
            Core.PlaySound(cfg.windupSound, obj.Location, cfg.windupVolume, 0.92 + 0.16 * math.random())
            if cfg.windupParticle then
                local offset = cfg.windupOffset or { 0.6, 0.0, 0.0 }
                local right = FVector(-direction.y, direction.x, 0.0)
                local at = obj.Location + direction * offset[1] + right * (offset[2] or 0.0)
                    + FVector(0.0, 0.0, offset[3] or 0.0)
                Core.SpawnFx(cfg.windupParticle, at, direction, cfg.windupLifetime)
            end

            if cfg.swingSound and cfg.swingSoundLead > 0.0 then
                self:Delay(math.max(0.0, cfg.windup - cfg.swingSoundLead), function()
                    Core.PlaySound(cfg.swingSound, center, cfg.swingVolume, 0.92 + 0.16 * math.random())
                end)
            end

            self:Delay(cfg.windup, function()
                -- 예고했던 자리를 그대로 때린다 (예고 중에 빠져나가면 피할 수 있다)
                self.data.phase = "recover"
                self:Commit()
                local hit = Core.DamageInRadius(center, cfg.attackRadius, cfg.targetTag, cfg.damage, obj)
                if cfg.swingSoundLead <= 0.0 then
                    Core.PlaySound(cfg.swingSound, center, cfg.swingVolume, 0.92 + 0.16 * math.random())
                end
                if #hit > 0 then Core.PlaySound(cfg.impactSound, center, 1.0, 0.95 + 0.1 * math.random()) end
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

    -- 포위: 가까워지면 대상 주변 attackRange 고리에서 자기 자리(방향)를 하나 맡아 그쪽으로 돌아 들어가 때린다.
    -- 자리는 맡을 때 대상에게 나보다 가까운 아군 수(순번)로 정한다: 0번은 정면, 1·2번은 양옆 60도, 3·4번은 120도, 5번은 뒤...
    -- 대상에서 벽에 막힌 방향은 건너뛴다. 2초 넘게 자리에 못 다가가면 다음 자리로 바꾼다
    local slotDir = nil                     -- 맡은 자리 방향 (대상 기준, 월드 고정)
    local slotTries = 0
    local slotProgressTimer, slotProgressDist = 0.0, nil
    local slotTarget = nil                  -- 자리를 맡은 대상의 UUID
    local yieldTimer = 0.0                  -- 0보다 크면 옆으로 비켜 주는 중 (아래 "비켜 주기")
    local yieldCheckTimer = 0.0

    local function ResetCrowd()
        slotDir, slotTries, slotTarget = nil, 0, nil
        slotProgressTimer, slotProgressDist = 0.0, nil
        yieldTimer, yieldCheckTimer = 0.0, 0.0
    end

    local function Reset()
        cfg = Core.Setup(CONFIG)
        surroundSide = ((obj.UUID * 7919) % 200) / 100.0 - 1.0
        ResetCrowd()
        Core.GetAbilitySystem():GiveAbility(MeleeAttack)
    end

    -- ---------- 엔진 콜백 ----------

    function BeginPlay()
        Reset()
    end

    function OnReload()
        Reset()
    end

    local function CountCloserAllies(targetActor, distance)
        local count = 0
        local tl = targetActor.Location
        for _, other in ipairs(FindActorsInRadius(tl, math.max(0.1, distance), "Enemy")) do
            if other.UUID ~= obj.UUID and Core.Horizontal(other.Location - tl):Length() < distance then
                count = count + 1
            end
        end
        return count
    end

    -- 자리 고리 반지름: 공격 거리 바로 안쪽 (멀수록 자리 수가 늘어난다)
    local function SlotRadius() return math.max(0.6, cfg.attackRange * 0.92) end

    local function MyRadius()
        local radius = 0.85
        pcall(function() radius = obj:GetCapsuleRadius() end)
        if not radius or radius <= 0.0 then radius = 0.85 end
        return radius
    end

    -- 고리 위 자리 각도 목록: 이웃 자리끼리 캡슐이 겹치지 않을 만큼 벌린다 (캡슐 0.85m, 고리 1.47m면 4자리: 정면, 양옆 90도, 뒤)
    local slotAngles, slotAnglesRadius = nil, nil
    local function SlotAngles()
        local ring = SlotRadius()
        if slotAngles and slotAnglesRadius == ring then return slotAngles end
        local half = math.min(1.0, (MyRadius() + 0.08) / ring)
        local minAngle = math.deg(2.0 * math.asin(half))
        local count = math.max(2, math.floor(360.0 / minAngle))
        local step = 360.0 / count
        slotAngles = { 0.0 }
        for k = 1, count - 1 do
            local a = math.ceil(k / 2) * step
            if a > 180.0 + 0.01 then break end
            slotAngles[#slotAngles + 1] = (k % 2 == 1) and a or -a
        end
        slotAnglesRadius = ring
        return slotAngles
    end

    -- point 근처(캡슐 지름 안)에 나 말고 다른 적이 서 있으면 true
    local function IsSpotTaken(point)
        local radius = MyRadius() * 1.6
        for _, other in ipairs(FindActorsInRadius(point, radius, "Enemy")) do
            if other.UUID ~= obj.UUID and Core.Horizontal(other.Location - point):Length() < radius then return true end
        end
        return false
    end

    local function PickSlot(targetActor, distance)
        local fromTarget = Core.Horizontal(obj.Location - targetActor.Location)
        if fromTarget:Length() < 0.01 then fromTarget = FVector(1, 0, 0) end
        fromTarget = fromTarget:Normalize()
        local origin = targetActor.Location + FVector(0, 0, 0.3)
        local side = surroundSide >= 0.0 and 1.0 or -1.0
        local angles = SlotAngles()
        local first = CountCloserAllies(targetActor, distance) + slotTries
        local count = #angles
        local fallback = nil
        for i = 0, count - 1 do
            local dir = Core.Rotate2D(fromTarget, angles[((first + i) % count) + 1] * side)
            if not Core.WallDistance(origin, dir, SlotRadius() + 0.7) then
                -- 이미 아군이 서 있는 자리는 건너뛴다 (다 차 있으면 벽 없는 첫 자리)
                if not IsSpotTaken(targetActor.Location + dir * SlotRadius()) then return dir end
                fallback = fallback or dir
            end
        end
        return fallback or fromTarget
    end

    -- ---------- 비켜 주기 ----------
    -- 공격 거리 안에서 쿨다운을 기다리는 동안, 바로 뒤(대상에서 더 먼 쪽, 같은 방향)에 들어오지 못한 아군이 있으면 자리를 내준다.
    --   1) 고리의 이웃 자리(벽·아군이 없는 곳)가 비어 있으면 대상을 바라본 채 옆걸음으로 그 자리로 옮긴다 ("ring")
    --   2) 이웃 자리가 다 찼으면 바깥 옆으로 물러나 뒤의 아군이 들어오게 하고, 다시 자리를 맡아 들어온다 ("backoff")
    local yieldMode = nil
    local yieldDir = nil

    local function IsAllyBlockedBehind(targetActor)
        local tl = targetActor.Location
        local myFrom = Core.Horizontal(obj.Location - tl)
        local myDist = myFrom:Length()
        if myDist < 0.01 then return false end
        myFrom = myFrom * (1.0 / myDist)
        for _, other in ipairs(FindActorsInRadius(obj.Location, 3.0, "Enemy")) do
            if other.UUID ~= obj.UUID then
                local of = Core.Horizontal(other.Location - tl)
                local od = of:Length()
                if od > myDist + 0.4 and od > cfg.attackRange + 0.2 and of:Dot(myFrom) / od > 0.5 then
                    return true
                end
            end
        end
        return false
    end

    local function CountAlliesNear(point, radius)
        local count = 0
        for _, other in ipairs(FindActorsInRadius(point, radius, "Enemy")) do
            if other.UUID ~= obj.UUID then count = count + 1 end
        end
        return count
    end

    local function StartYield(targetActor)
        local tl = targetActor.Location
        local myFrom = Core.Horizontal(obj.Location - tl)
        if myFrom:Length() < 0.01 then return false end
        myFrom = myFrom:Normalize()
        local origin = tl + FVector(0, 0, 0.3)
        local angles = SlotAngles()
        local step = math.abs(angles[2] or 90.0)
        -- 1) 이웃 자리
        for _, angle in ipairs({ step, -step, step * 2.0, -step * 2.0 }) do
            if math.abs(angle) <= 180.0 then
                local dir = Core.Rotate2D(myFrom, angle)
                if not Core.WallDistance(origin, dir, SlotRadius() + 0.7)
                    and not IsSpotTaken(tl + dir * SlotRadius()) then
                    slotDir, slotTarget = dir, targetActor.UUID
                    yieldMode, yieldTimer = "ring", 1.2
                    return true
                end
            end
        end
        -- 2) 바깥 옆으로 물러나기 (덜 붐비고 벽이 없는 쪽)
        local here = obj.Location + FVector(0, 0, 0.3)
        local best, bestCount = nil, 1e9
        for _, angle in ipairs({ 70, -70, 110, -110 }) do
            local dir = Core.Rotate2D(myFrom, angle)
            if not Core.WallDistance(here, dir, 1.6) then
                local count = CountAlliesNear(obj.Location + dir * 2.0, 1.4)
                if count < bestCount then best, bestCount = dir, count end
            end
        end
        if not best then return false end -- 좁은 통로: 비킬 데가 없다
        yieldDir = best
        yieldMode, yieldTimer = "backoff", 0.9
        return true
    end

    -- 비켜 주는 중: 대상을 계속 바라보며 옆걸음
    local function DoYield(targetActor, dt)
        yieldTimer = yieldTimer - dt
        Core.FaceLocation(targetActor.Location)
        local move
        if yieldMode == "ring" then
            move = Core.Horizontal(targetActor.Location + slotDir * SlotRadius() - obj.Location)
            if move:Length() < 0.3 then yieldTimer = 0.0 end
        else
            move = yieldDir
        end
        if yieldTimer <= 0.0 or not Core.StrafeTo(move, dt, 1.0) then
            if yieldMode == "backoff" then
                -- 물러났으면 새 자리를 맡아 다시 들어온다 (뒤의 아군이 들어간 뒤라 다른 자리가 된다)
                slotDir = nil
                slotTries = slotTries + 1
            end
            yieldTimer, yieldMode = 0.0, nil
            Core.Stop()
        end
    end

    local function HoldInRange(targetActor, dt)
        yieldCheckTimer = yieldCheckTimer - dt
        if yieldCheckTimer <= 0.0 then
            yieldCheckTimer = 0.3
            if IsAllyBlockedBehind(targetActor) and StartYield(targetActor) then
                DoYield(targetActor, dt)
                return
            end
        end
        Core.FaceLocation(targetActor.Location) -- 쿨다운 중
        Core.Stop()
    end

    -- 맡은 자리로 간다. 자리가 대상 너머(뒤쪽)면 옆으로 크게 돌아서 간다 (대상을 뚫고 지나가지 않게)
    local function MoveToSlot(targetActor, distance, dt)
        local tl = targetActor.Location
        local goal = tl + slotDir * SlotRadius()
        local toGoal = Core.Horizontal(goal - obj.Location):Length()
        local fromTarget = Core.Horizontal(obj.Location - tl)
        if fromTarget:Length() > 0.01 then fromTarget = fromTarget:Normalize() end
        local moveTo = goal
        if fromTarget:Dot(slotDir) < -0.2 and distance < 6.0 then
            -- 자리 쪽 옆으로 비켜 선 중간 지점을 먼저 지난다
            local cross = fromTarget.x * slotDir.y - fromTarget.y * slotDir.x
            local around = Core.Rotate2D(fromTarget, cross >= 0.0 and 90 or -90)
            if not Core.WallDistance(tl + FVector(0, 0, 0.3), around, 3.0) then
                moveTo = tl + around * 2.5
            end
        end
        local onPath = Core.ChaseTo(moveTo, dt, toGoal < 1.5)

        -- 2초 동안 자리 쪽으로 0.5m도 못 가까워졌으면 다음 자리를 맡는다 (경로가 없으면 더 빨리)
        slotProgressTimer = slotProgressTimer + dt
        if not onPath and toGoal >= 1.5 then slotProgressTimer = slotProgressTimer + dt end
        if not slotProgressDist then
            slotProgressDist = toGoal
        elseif slotProgressTimer >= 2.0 then
            if slotProgressDist - toGoal < 0.5 then
                slotTries = slotTries + 1
                slotDir = nil
            end
            slotProgressTimer, slotProgressDist = 0.0, toGoal
        end
    end

    local function Approach(targetActor, dt)
        local distance = Core.DistanceTo(targetActor)
        local seen = Core.CanSee(targetActor)
        if not seen then
            -- 안 보이면 어그로 중엔 지금 위치로, 아니면 마지막으로 본 곳으로 (경로 이동 또는 벽 피하기)
            ResetCrowd()
            Core.ChaseTo(Core.ChaseGoal(targetActor), dt, false)
            return
        end
        if distance > cfg.surroundRadius then
            -- 멀면 대상 쪽으로 경로 이동 (적마다 조금씩 다른 쪽으로 비켜서 한 줄로 오지 않게)
            ResetCrowd()
            local fromTarget = Core.Horizontal(obj.Location - targetActor.Location):Normalize()
            local offset = Core.Rotate2D(fromTarget, surroundSide * cfg.surroundAngle)
            Core.ChaseTo(targetActor.Location + offset * SlotRadius(), dt, false)
            return
        end
        if slotTarget ~= targetActor.UUID then
            slotDir, slotTries, slotTarget = nil, 0, targetActor.UUID
        end
        if not slotDir then
            slotDir = PickSlot(targetActor, distance)
            slotProgressTimer, slotProgressDist = 0.0, nil
        end
        MoveToSlot(targetActor, distance, dt)
    end

    function Tick(dt)
        Core.Tick(dt)
        if Core.IsBusy() then return end -- 죽음·경직·멈춤·공격 중

        local targetActor = Core.UpdateTarget(dt)
        if not targetActor then
            Core.Stop()
            return
        end
        if targetActor:HasTag("MechaBarrier") then
            local surface, _, approach = targetActor:GetMechaBarrierContact(obj, 0.15)
            local height = math.abs(surface.z - obj.Location.z)
            if Core.DistanceTo(targetActor) <= cfg.attackRange and height <= Core.DEFAULT_HEIGHT
                and Core.CanSee(targetActor) then
                Core.FaceLocation(surface)
                Core.Stop()
                Core.GetAbilitySystem():TryActivate("Ability.Attack.Melee", targetActor)
            else
                Core.ChaseTo(approach, dt, false)
            end
            return
        end
        if yieldTimer > 0.0 then
            DoYield(targetActor, dt) -- 비켜 주는 중 (쿨다운이 끝나도 끝까지 비킨다)
            return
        end
        if Core.DistanceTo(targetActor) <= cfg.attackRange and Core.CanSee(targetActor) then
            if not Core.GetAbilitySystem():TryActivate("Ability.Attack.Melee", targetActor) then
                HoldInRange(targetActor, dt) -- 쿨다운 중: 뒤에 막힌 아군이 있으면 옆으로 비켜 준다
            end
        else
            Approach(targetActor, dt)
        end
    end

    -- GetAbilitySystem / OnDamage / IsDead / Heal / OnHit 메시지 (EnemyCore.InstallMessages)
    Core.InstallMessages()
end
