-- 원거리 적 공통 두뇌: 대상과 거리를 유지하다가, 원거리 공격 어빌리티(조준 예고 뒤 정해진 시각마다 총구에서 지면 발사체)를 쓴다.
-- 모델마다 공격 애니메이션의 "발사 프레임"에 맞춰 volleys 시각을 적어 두면 탄이 애니메이션과 맞아떨어진다.
--
-- GAS: 공격은 Ability.Attack.Ranged 어빌리티다 (State.Attacking을 붙이고, 쿨다운은 마지막 사격 순간 건다).
--   사격 중에 경직(State.Stunned)되면 남은 사격이 취소되고 recover초 동안 State.Recovering으로 멈춘다.
--   처음 나타났을 때는 cooldown의 절반만큼 쿨다운이 걸린 채로 시작한다.
--
-- 사용 (적 스크립트 한 줄):
--   require("Enemy/RangedBrain")({ maxHealth = 3, volleys = { ... }, ... })
-- require는 부른 스크립트의 environment에서 실행되므로, 이 함수가 정의하는 BeginPlay·Tick 등은 그 스크립트의 콜백이 된다.
--
-- 공격 타임라인 (모든 시각은 조준 시작부터 초):
--   0          멈추고 대상 쪽으로 방향 고정, 예고선 표시
--   animAt     애님 블루프린트 IsAttacking을 켠다 (공격 애니메이션 시작)
--   volleys[i].t  i번째 사격. 예고선은 그 선의 마지막 사격 시각까지 남는다
--   마지막 사격 + recover  다시 움직인다
--
-- volley 항목:
--   t        발사 시각
--   muzzles  { {앞, 오른쪽, 위}, ... } 액터(캡슐 중심) 기준 총구 위치(m). 생략하면 { {1.0, 0.0, 0.0} }
--   shots    총구마다 쏘는 발 수 (2 이상이면 부채꼴, 기본 cfg.shots)
--   spread   부채꼴 사이 각도 (기본 cfg.spreadDegrees)
--   speed, radius, damage, lifetime, color  탄 설정 덮어쓰기 (기본 cfg.bolt*)
--   muzzleFx, trail, impact  파티클 덮어쓰기 (기본 cfg.muzzleFx, cfg.trailFx, cfg.impactFx)
--
-- 파티클 (모두 선택, Particles/*.particle 경로):
--   muzzleFx   사격마다 총구에서 (총구 방향을 바라본다)
--   chargeFx   조준 시작 뒤 chargeAt초에 chargeMuzzle 위치에서 (충전 연출)
--   trailFx    탄을 따라다니는 궤적. trailHeight는 바닥에서의 높이
--   impactFx   탄이 대상에 맞은 자리에서
--   deathParticle  죽을 때 몸에서 (EnemyCore)
--   pitch    사격음 높이 (기본 1.4)

local Ability = require("GAS/Ability")
local Core = require("Enemy/EnemyCore")

local DEFAULTS = {
    animLock = true,            -- 공격·피격 애니메이션 중엔 이동·회전하지 않는다 (EnemyCore)
    requireSight = true,        -- 벽 너머의 플레이어는 못 본다 (EnemyCore). 보이지 않으면 쏘지 않고 보이는 곳으로 움직인다
    strafeScale = 0.6,          -- 적정 거리에서 옆으로 움직이는 속도 비율 (0이면 가만히 선다)
    strafeTime = { 1.2, 2.5 },  -- 옆걸음 방향을 바꾸는 간격 (초, 최소·최대)
    maxHealth = 3,
    walkSpeed = 350.0,
    detectionRadius = 60.0,     -- 보이면 이 거리에서 알아챈다 (맞거나 경보를 받으면 더 멀리서도: EnemyCore aggro)
    loseRadius = 75.0,
    knockback = 7.0,

    preferMin = 8.0,        -- 대상이 이보다 가까우면 물러난다
    preferMax = 21.0,       -- 대상이 이보다 멀면 다가간다
    fireRange = 30.0,       -- 이 거리 안이면 쏠 수 있다
    aimTime = 0.8,          -- volleys가 없을 때: 조준 예고 뒤 한 번 쏜다
    animAt = 0.0,
    volleys = nil,
    recover = 0.4,
    cooldown = 2.0,
    retreatScale = 0.7,     -- 뒷걸음질 속도 비율
    minFireDistance = nil,  -- 이보다 가까우면 쏘지 않고 물러난다 (nil이면 preferMin의 절반)
    leadTarget = 0.0,       -- 대상이 움직이는 쪽으로 미리 겨누는 정도 (0 = 지금 위치, 1 = 탄이 닿을 때 있을 자리)
    trackDuringAttack = false, -- 켜면 일제사격(volley)마다 대상을 다시 겨눈다 (끄면 공격 시작 때 방향 그대로)

    boltSpeed = 9.0,
    boltRadius = 0.5,
    boltDamage = 1,
    boltLifetime = 3.4,
    boltColor = nil,
    shots = 1,
    spreadDegrees = 15.0,

    muzzleFx = nil,
    chargeFx = nil,
    chargeAt = 0.0,
    chargeLifetime = 1.2,
    chargeMuzzle = nil,
    trailFx = nil,
    trailHeight = 0.8,
    impactFx = nil,
    aimMontage = nil,
    fireSound = "Sounds/Weapons_Rifle_Noise-Exterior-Close_01.WAV",
    fireVolume = 0.6,
    firePitch = nil,        -- 정하면 volley.pitch 대신 이 사격음 높이를 쓴다
    fireFx = nil,
    deathShake = 0.1,
}

return function(config)
    local CONFIG = {}
    for k, v in pairs(DEFAULTS) do CONFIG[k] = v end
    for k, v in pairs(config or {}) do CONFIG[k] = v end

    local cfg

    local function Rotate(direction, degrees)
        local r = math.rad(degrees)
        local c, s = math.cos(r), math.sin(r)
        return FVector(direction.x * c - direction.y * s, direction.x * s + direction.y * c, 0.0)
    end

    local function Volleys()
        return cfg.volleys or { { t = cfg.aimTime } }
    end

    local function MuzzlePosition(aimDirection, muzzle)
        local right = Rotate(aimDirection, 90.0)
        return obj.Location + aimDirection * muzzle[1] + right * (muzzle[2] or 0.0) + FVector(0.0, 0.0, muzzle[3] or 0.0)
    end

    -- volley 하나가 쏘는 (총구 위치, 방향) 목록
    local function Shots(aimDirection, volley)
        local list = {}
        local n = math.max(1, math.floor(volley.shots or cfg.shots))
        local spread = volley.spread or cfg.spreadDegrees
        for _, muzzle in ipairs(volley.muzzles or { { 1.0, 0.0 } }) do
            for i = 1, n do
                list[#list + 1] = {
                    from = MuzzlePosition(aimDirection, muzzle),
                    direction = Rotate(aimDirection, (i - (n + 1) / 2) * spread),
                }
            end
        end
        return list
    end

    -- 대상 속도: 엔진 Velocity 단위에 기대지 않고 위치 변화로 잰다 (부드럽게)
    local tracked, trackedPos, trackedVel = nil, nil, FVector(0, 0, 0)
    local function TrackTarget(targetActor, dt)
        if not targetActor or not targetActor:IsValid() or dt <= 0 then return end
        local pos = targetActor.Location
        if tracked == targetActor and trackedPos then
            local v = (pos - trackedPos) * (1.0 / dt)
            v = FVector(v.x, v.y, 0.0)
            if v:Length() > 40.0 then v = FVector(0, 0, 0) end -- 순간이동(리스폰 등)은 무시
            local k = math.min(1.0, dt * 8.0)
            trackedVel = trackedVel + (v - trackedVel) * k
        else
            trackedVel = FVector(0, 0, 0)
        end
        tracked, trackedPos = targetActor, pos
    end

    -- 조준 방향 (수평). leadTarget만큼 탄이 닿을 때 대상이 있을 자리를 겨눈다
    local function AimAt(targetActor, speed)
        local lead = cfg.leadTarget or 0.0
        if lead <= 0.0 or tracked ~= targetActor then return Core.DirectionTo(targetActor.Location) end
        local distance = Core.DistanceTo(targetActor)
        local time = math.min(1.2, distance / math.max(1.0, speed or cfg.boltSpeed))
        return Core.DirectionTo(targetActor.Location + trackedVel * (time * lead))
    end

    local function ShowTelegraphs(aimDirection)
        -- 총구마다 정면 선 하나만 그린다 (데칼 수를 줄인다). 그 총구의 마지막 사격 시각까지 남는다
        local lines, order = {}, {}
        for _, volley in ipairs(Volleys()) do
            local length = (volley.speed or cfg.boltSpeed) * (volley.lifetime or cfg.boltLifetime)
            local width = math.max(0.8, (volley.radius or cfg.boltRadius) * 2.0)
            for _, muzzle in ipairs(volley.muzzles or { { 1.0, 0.0 } }) do
                local key = tostring(muzzle[1]) .. "/" .. tostring(muzzle[2] or 0.0)
                local line = lines[key]
                if not line then
                    line = { from = MuzzlePosition(aimDirection, muzzle) }
                    lines[key] = line
                    order[#order + 1] = line
                end
                line.duration = volley.t
                line.length = math.min(length, cfg.fireRange)
                line.width = width
            end
        end
        for _, line in ipairs(order) do
            Core.ShowLineTelegraph(line.from, aimDirection, line.length, line.width,
                math.max(0.1, line.duration), Core.COLOR_WARN)
        end
    end

    local function FireVolley(aimDirection, volley, aimPoint)
        local projectiles = {}
        local attackPower = Core.GetAbilitySystem():Get("AttackPower", 1)
        for _, shot in ipairs(Shots(aimDirection, volley)) do
            projectiles[#projectiles + 1] = {
                from = shot.from,
                direction = shot.direction,
                aimPoint = aimPoint,
                speed = volley.speed or cfg.boltSpeed,
                radius = volley.radius or cfg.boltRadius,
                damage = (volley.damage or cfg.boltDamage) * attackPower,
                targetTag = cfg.targetTag,
                lifetime = volley.lifetime or cfg.boltLifetime,
                color = volley.color or cfg.boltColor,
                trail = volley.trail or cfg.trailFx,
                trailHeight = cfg.trailHeight,
                impact = volley.impact or cfg.impactFx,
            }
        end
        -- 발사된 탄은 스포너가 사수의 시체를 숨기거나 재사용해도 살아 있어야 한다.
        SpawnActor("AActor", obj.Location, nil, {
            script = "Content/Scripts/Enemy/RangedVolley.lua",
            args = projectiles,
        })
        for _, muzzle in ipairs(volley.muzzles or { { 1.0, 0.0 } }) do
            Core.SpawnFx(volley.muzzleFx or cfg.muzzleFx, MuzzlePosition(aimDirection, muzzle), aimDirection, 1.5)
        end
        Core.PlaySound(cfg.fireSound, obj.Location, cfg.fireVolume,
            (cfg.firePitch or volley.pitch or 1.4) * (0.95 + 0.1 * math.random()))
        Core.ActivateFx(cfg.fireFx)
    end

    -- ---------- 어빌리티: 원거리 공격 ----------
    -- self.data: aim(조준 방향), next(다음 volley 번호), anim/charge(연출을 켰는지), phase("attack"|"recover")
    local RangedAttack = Ability.Define({
        name = "EnemyRanged",
        tags = { "Ability.Attack.Ranged" },
        activationBlocked = { "State.Dead", "State.Stunned", "State.Recovering" },
        activationOwnedTags = { "State.Attacking" },
        cancelOnTags = { "State.Stunned", "State.Dead" },
        cooldown = function() return cfg.cooldown end,
        autoCommit = false, -- 쿨다운은 마지막 사격 순간부터 (도중에 끊기면 쿨다운 없음)

        OnActivate = function(self, targetActor)
            Core.Stop()
            local aim = AimAt(targetActor, (Volleys()[1] or {}).speed)
            self.data.target = targetActor
            Core.FaceDirection(aim, true)
            ShowTelegraphs(aim)
            Core.PlayMontage(cfg.aimMontage)
            self.data.aim = aim
            if targetActor:HasTag("MechaBarrier") then
                self.data.aimPoint = targetActor:GetMechaBarrierContact(obj, 0.15)
            end
            self.data.next = 1
            self.data.phase = "attack"
        end,

        OnTick = function(self, dt)
            local d = self.data
            if d.phase ~= "attack" then return end
            local t = self.elapsed
            if cfg.chargeFx and not d.charge and t >= cfg.chargeAt then
                d.charge = true
                Core.SpawnFx(cfg.chargeFx, MuzzlePosition(d.aim, cfg.chargeMuzzle or { 1.0, 0.0 }), d.aim,
                    cfg.chargeLifetime)
            end
            if not d.anim and t >= cfg.animAt then
                d.anim = true
                Core.Anim("IsAttacking")
            end
            local volleys = Volleys()
            while d.next <= #volleys and t >= volleys[d.next].t do
                if cfg.trackDuringAttack and not d.aimPoint and d.target and d.target:IsValid() then
                    d.aim = AimAt(d.target, volleys[d.next].speed)
                    Core.FaceDirection(d.aim, true)
                end
                FireVolley(d.aim, volleys[d.next], d.aimPoint)
                d.next = d.next + 1
            end
            if d.next > #volleys then
                d.phase = "recover"
                self:Commit()
                self:Delay(cfg.recover, function() self:End() end)
            end
        end,

        OnEnd = function(self, cancelled)
            -- 사격 중에 경직으로 끊기면 잠시 멈춘다
            if cancelled and self.data.phase == "attack" and not Core.IsDead() then
                Core.Recover(cfg.recover)
            end
        end,
    })

    local function Reset()
        cfg = Core.Setup(CONFIG)
        local asc = Core.GetAbilitySystem()
        asc:GiveAbility(RangedAttack)
        asc:StartCooldown("Ability.Attack.Ranged", cfg.cooldown * 0.5)
    end

    -- ---------- 엔진 콜백 ----------

    function BeginPlay()
        Reset()
    end

    function OnReload()
        Reset()
    end

    -- 적정 거리에서 좌우로 움직여 맞히기 어렵게 한다
    local strafeSign = 1.0
    local strafeTimer = 0.0

    local function Strafe(toTarget, dt)
        strafeTimer = strafeTimer - dt
        if strafeTimer <= 0.0 then
            strafeSign = (math.random() < 0.5) and -1.0 or 1.0
            strafeTimer = cfg.strafeTime[1] + math.random() * (cfg.strafeTime[2] - cfg.strafeTime[1])
        end
        Core.FaceDirection(toTarget)
        if cfg.strafeScale <= 0.0 then
            Core.Stop()
            return
        end
        local side = FVector(-toTarget.y, toTarget.x, 0.0) * strafeSign
        if not Core.StrafeTo(side, dt, cfg.strafeScale) then
            strafeSign = -strafeSign -- 벽이면 반대로
            strafeTimer = cfg.strafeTime[1]
            if not Core.StrafeTo(side * -1.0, dt, cfg.strafeScale) then Core.Stop() end
        end
    end

    function Tick(dt)
        Core.Tick(dt)
        if (cfg.leadTarget or 0) > 0 then TrackTarget(Core.GetTarget(), dt) end -- 공격 중에도 대상 움직임을 잰다
        if Core.IsBusy() then return end -- 죽음·경직·멈춤·공격 중

        local targetActor = Core.UpdateTarget(dt)
        if not targetActor then
            Core.Stop()
            return
        end

        local distance = Core.DistanceTo(targetActor)
        local toTarget = Core.DirectionTo(targetActor.Location)
        local seen = Core.CanSee(targetActor)
        if not seen then
            -- 안 보이면 쏘지 않고 (어그로 중엔 지금 위치, 아니면 마지막으로 본 곳으로) 가서 시야를 잡는다
            Core.ChaseTo(Core.ChaseGoal(targetActor), dt, false)
            return
        end
        if distance <= cfg.fireRange and distance >= (cfg.minFireDistance or cfg.preferMin * 0.5)
            and Core.GetAbilitySystem():TryActivate("Ability.Attack.Ranged", targetActor) then
            return
        end
        if distance < cfg.preferMin then
            Core.FaceDirection(toTarget)
            if not Core.StrafeTo(toTarget * -1.0, dt, cfg.retreatScale) then
                Strafe(toTarget, dt) -- 뒤가 막혔으면 옆으로 빠진다
            end
        elseif distance > cfg.preferMax then
            Core.ChaseTo(targetActor.Location, dt, distance < 15.0)
        else
            Strafe(toTarget, dt)
        end
    end

    -- GetAbilitySystem / OnDamage / IsDead / Heal / OnHit 메시지 (EnemyCore.InstallMessages)
    Core.InstallMessages()
end
