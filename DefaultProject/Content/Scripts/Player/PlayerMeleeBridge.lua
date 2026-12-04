-- 플레이어의 근접 공격이 Lua 적에게 들어가도록 잇는 임시 다리.
-- 플레이어 C++ 검 공격은 기존 좀비만 때리므로, 왼쪽 클릭을 같이 보고 몸 앞 범위에 OnDamage를 보낸다.
-- 클릭 이동 씬에서는 플레이어가 클릭 지점으로 걸어가며 몸이 돌아가므로, 판정 순간 사거리 안의 가장 가까운 적 쪽으로
-- 휘두른다 (없으면 바라보는 방향).
-- 플레이어 담당이 공격 판정에서 직접 Core.DamageInRadius를 부르게 되면 이 스크립트는 떼면 된다.

local Core = require("Enemy/EnemyCore")

local CONFIG = {
    hitDelay = 0.15,        -- 클릭 후 판정까지 (휘두르는 동작에 맞춘다)
    cooldown = 0.35,        -- 연속 클릭 간격
    reach = 1.2,            -- 몸 앞 이 거리 지점을 중심으로
    radius = 1.3,
    aimRange = 2.5,         -- 이 거리 안의 적이 있으면 그쪽으로 휘두른다 (reach + radius 이하)
    damage = 1,
    hitStop = 0.04,         -- 맞혔을 때 히트스톱
    hitShake = 0.1,
}

local cooldownTimer = 0.0
local pendingTimer = nil

-- 사거리 안의 가장 가까운 적 쪽 방향. 없으면 바라보는 방향.
local function SwingDirection()
    local best, bestDistance
    for _, actor in ipairs(Core.FindInCylinder(obj.Location, CONFIG.aimRange, "Enemy")) do
        local d = Core.DistanceTo(actor)
        if not best or d < bestDistance then best, bestDistance = actor, d end
    end
    if best and bestDistance > 0.001 then
        local direction = Core.DirectionTo(best.Location)
        Core.FaceDirection(direction)
        return direction
    end
    return Core.Horizontal(obj:GetForwardVector()):Normalize()
end

function BeginPlay()
    cooldownTimer = 0.0
    pendingTimer = nil
end

function Tick(dt)
    if obj:SendMessage("IsDead") == true then return end
    cooldownTimer = math.max(0.0, cooldownTimer - dt)

    if pendingTimer then
        pendingTimer = pendingTimer - dt
        if pendingTimer <= 0.0 then
            pendingTimer = nil
            local center = obj.Location + SwingDirection() * CONFIG.reach
            if #Core.DamageInRadius(center, CONFIG.radius, "Enemy", CONFIG.damage, obj) > 0 then
                Core.HitStop(CONFIG.hitStop)
                Core.Shake(CONFIG.hitShake)
            end
        end
    end

    if cooldownTimer <= 0.0 and IsLeftMouseButtonPressed() then
        cooldownTimer = CONFIG.cooldown
        pendingTimer = CONFIG.hitDelay
    end
end
