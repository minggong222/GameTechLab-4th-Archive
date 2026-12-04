-- 원거리 적 공통 두뇌: 대상과 거리를 유지하다가, 조준 예고(바닥 점선) 뒤 정해진 시각마다 총구에서 지면 발사체를 쏜다.
-- 모델마다 공격 애니메이션의 "발사 프레임"에 맞춰 volleys 시각을 적어 두면 탄이 애니메이션과 맞아떨어진다.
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

local Core = require("Enemy/EnemyCore")

local DEFAULTS = {
    maxHealth = 3,
    walkSpeed = 350.0,
    detectionRadius = 30.0,
    loseRadius = 40.0,
    knockback = 7.0,

    preferMin = 6.0,        -- 대상이 이보다 가까우면 물러난다
    preferMax = 12.0,       -- 대상이 이보다 멀면 다가간다
    fireRange = 16.0,       -- 이 거리 안이면 쏠 수 있다
    aimTime = 0.8,          -- volleys가 없을 때: 조준 예고 뒤 한 번 쏜다
    animAt = 0.0,
    volleys = nil,
    recover = 0.4,
    cooldown = 2.0,
    retreatScale = 0.7,     -- 뒷걸음질 속도 비율

    boltSpeed = 9.0,
    boltRadius = 0.5,
    boltDamage = 1,
    boltLifetime = 2.5,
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
    fireFx = nil,
    deathShake = 0.1,
}

return function(config)
    local CONFIG = {}
    for k, v in pairs(DEFAULTS) do CONFIG[k] = v end
    for k, v in pairs(config or {}) do CONFIG[k] = v end

    local state       -- "move" | "attack" | "recover" | "dead"
    local stateTimer
    local cooldownTimer
    local aimDirection
    local attackTime
    local nextVolley
    local animStarted
    local chargeStarted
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

    local function Volleys()
        return cfg.volleys or { { t = cfg.aimTime } }
    end

    local function MuzzlePosition(muzzle)
        local right = Rotate(aimDirection, 90.0)
        return obj.Location + aimDirection * muzzle[1] + right * (muzzle[2] or 0.0) + FVector(0.0, 0.0, muzzle[3] or 0.0)
    end

    -- volley 하나가 쏘는 (총구 위치, 방향) 목록
    local function Shots(volley)
        local list = {}
        local n = math.max(1, math.floor(volley.shots or cfg.shots))
        local spread = volley.spread or cfg.spreadDegrees
        for _, muzzle in ipairs(volley.muzzles or { { 1.0, 0.0 } }) do
            for i = 1, n do
                list[#list + 1] = {
                    from = MuzzlePosition(muzzle),
                    direction = Rotate(aimDirection, (i - (n + 1) / 2) * spread),
                }
            end
        end
        return list
    end

    local function ShowTelegraphs()
        -- 총구마다 정면 선 하나만 그린다 (데칼 수를 줄인다). 그 총구의 마지막 사격 시각까지 남는다
        local lines, order = {}, {}
        for _, volley in ipairs(Volleys()) do
            local length = (volley.speed or cfg.boltSpeed) * (volley.lifetime or cfg.boltLifetime)
            local width = math.max(0.8, (volley.radius or cfg.boltRadius) * 2.0)
            for _, muzzle in ipairs(volley.muzzles or { { 1.0, 0.0 } }) do
                local key = tostring(muzzle[1]) .. "/" .. tostring(muzzle[2] or 0.0)
                local line = lines[key]
                if not line then
                    line = { from = MuzzlePosition(muzzle) }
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

    local function StartAttack(targetActor)
        Core.Stop()
        aimDirection = Core.DirectionTo(targetActor.Location)
        Core.FaceDirection(aimDirection)
        ShowTelegraphs()
        Core.PlayMontage(cfg.aimMontage)
        attackTime = 0.0
        nextVolley = 1
        animStarted = false
        chargeStarted = false
        Enter("attack")
    end

    local function FireVolley(volley)
        for _, shot in ipairs(Shots(volley)) do
            Core.FireGroundProjectile({
                from = shot.from,
                direction = shot.direction,
                speed = volley.speed or cfg.boltSpeed,
                radius = volley.radius or cfg.boltRadius,
                damage = volley.damage or cfg.boltDamage,
                lifetime = volley.lifetime or cfg.boltLifetime,
                color = volley.color or cfg.boltColor,
                trail = volley.trail or cfg.trailFx,
                trailHeight = cfg.trailHeight,
                impact = volley.impact or cfg.impactFx,
            })
        end
        for _, muzzle in ipairs(volley.muzzles or { { 1.0, 0.0 } }) do
            Core.SpawnFx(volley.muzzleFx or cfg.muzzleFx, MuzzlePosition(muzzle), aimDirection, 1.5)
        end
        Core.PlaySound(cfg.fireSound, obj.Location, cfg.fireVolume, volley.pitch or 1.4)
        Core.ActivateFx(cfg.fireFx)
    end

    local function TickAttack(dt)
        attackTime = attackTime + dt
        if cfg.chargeFx and not chargeStarted and attackTime >= cfg.chargeAt then
            chargeStarted = true
            Core.SpawnFx(cfg.chargeFx, MuzzlePosition(cfg.chargeMuzzle or { 1.0, 0.0 }), aimDirection, cfg.chargeLifetime)
        end
        if not animStarted and attackTime >= cfg.animAt then
            animStarted = true
            Core.Anim("IsAttacking")
        end
        local volleys = Volleys()
        while nextVolley <= #volleys and attackTime >= volleys[nextVolley].t do
            FireVolley(volleys[nextVolley])
            nextVolley = nextVolley + 1
        end
        if nextVolley > #volleys then
            cooldownTimer = cfg.cooldown
            Enter("recover", cfg.recover)
        end
    end

    local function Reset()
        cfg = Core.Setup(CONFIG, {
            onStagger = function()
                -- 경직이 걸리면 남은 사격은 취소된다
                if state == "attack" then Enter("recover", cfg.recover) end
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
        Core.Tick(dt) -- 쏜 탄은 죽은 뒤에도 정리될 때까지 움직인다
        if state == "dead" then return end
        cooldownTimer = math.max(0.0, cooldownTimer - dt)
        stateTimer = stateTimer - dt
        if Core.IsStunned() then
            if state == "attack" then Enter("recover", cfg.recover) end
            return
        end

        if state == "attack" then
            TickAttack(dt)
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
            StartAttack(targetActor)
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
end
