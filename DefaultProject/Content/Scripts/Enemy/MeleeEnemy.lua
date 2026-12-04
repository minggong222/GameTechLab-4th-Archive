-- 근접 적: 대상 탐색 → 추적 → 예고 후 휘두르기 → 경직, 맞으면 밀려나고 체력이 0이면 래그돌.
-- Character 액터에 ScriptComponent로 붙인다 (메시·애님 블루프린트는 에디터에서 지정).
-- 스포너에서: SpawnActor("Character", pos, nil, { script = "Content/Scripts/Enemy/MeleeEnemy.lua",
--                                                 args = { maxHealth = 8, damage = 2 } })
-- 데미지 규약과 태그는 EnemyCore.lua 맨 위를 본다.

local Core = require("Enemy/EnemyCore")

local CONFIG = {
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
    hitShake = 0.0,
    deathShake = 0.15,
}

local state       -- "chase" | "windup" | "recover" | "dead"
local stateTimer
local cooldownTimer
local attackCenter
local cfg

local function Enter(newState, duration)
    if newState ~= state then Core.Log("state " .. tostring(state) .. " -> " .. newState) end
    state = newState
    stateTimer = duration or 0.0
end

local function StartAttack(targetActor)
    Core.FaceLocation(targetActor.Location)
    Core.Stop()
    attackCenter = obj.Location + obj:GetForwardVector() * cfg.attackReach
    Core.ShowTelegraph(attackCenter, cfg.attackRadius, cfg.windup)
    Core.Anim("IsAttacking")
    Core.PlayMontage(cfg.attackMontage)
    Enter("windup", cfg.windup)
end

local function Swing()
    -- 예고했던 자리를 그대로 때린다 (예고 중에 빠져나가면 피할 수 있다)
    Core.DamageInRadius(attackCenter, cfg.attackRadius, cfg.targetTag, cfg.damage, obj)
    Core.PlaySound(cfg.swingSound, attackCenter)
    Core.ActivateFx(cfg.swingFx)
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
