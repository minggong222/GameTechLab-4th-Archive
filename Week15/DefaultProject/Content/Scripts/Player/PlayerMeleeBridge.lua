-- 플레이어 근접 공격 어빌리티 (Ability.Attack.Melee).
-- 플레이어 C++ 검 공격은 기존 좀비만 때리므로, 왼쪽 클릭으로 이 어빌리티를 발동해 몸 앞 범위에 GE_Damage를 건다.
-- 클릭 이동 씬에서는 플레이어가 클릭 지점으로 걸어가며 몸이 돌아가므로, 판정 순간 사거리 안의 가장 가까운 적 쪽으로
-- 휘두른다 (없으면 바라보는 방향).
--
-- 플레이어 액터에 PlayerHealth.lua(ASC 주인)와 함께 붙인다. 이 스크립트는 그 ASC를 찾아 어빌리티를 준 뒤 입력만 본다.
-- 죽었거나(State.Dead) 경직(State.Stunned) 중이면 발동하지 않고, 쿨다운은 Cooldown.PlayerMelee 태그로 건다.

local AbilitySystem = require("GAS/AbilitySystem")
local Ability = require("GAS/Ability")
local Core = require("Enemy/EnemyCore")

local CONFIG = {
    hitDelay = 0.15,        -- 발동 후 판정까지 (휘두르는 동작에 맞춘다)
    cooldown = 0.35,        -- 연속 발동 간격 (발동 순간부터)
    reach = 1.2,            -- 몸 앞 이 거리 지점을 중심으로
    radius = 1.3,
    aimRange = 2.5,         -- 이 거리 안의 적이 있으면 그쪽으로 휘두른다 (reach + radius 이하)
    damage = 1,
    hitStop = 0.04,         -- 맞혔을 때 히트스톱
    hitShake = 0.1,
}

-- 사거리 안의 가장 가까운 적 쪽 방향. 없으면 바라보는 방향.
local function SwingDirection()
    local best, bestDistance
    for _, actor in ipairs(Core.FindInCylinder(obj.Location, CONFIG.aimRange, "Enemy")) do
        local d = Core.DistanceTo(actor)
        if not best or d < bestDistance then best, bestDistance = actor, d end
    end
    if best and bestDistance > 0.001 then
        local direction = Core.DirectionTo(best.Location)
        Core.FaceDirection(direction, true)
        return direction
    end
    return Core.Horizontal(obj:GetForwardVector()):Normalize()
end

local MeleeAttack = Ability.Define({
    name = "PlayerMelee",
    tags = { "Ability.Attack.Melee" },
    activationBlocked = { "State.Dead", "State.Stunned" },
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Dead" },
    cooldown = CONFIG.cooldown,

    OnActivate = function(self)
        self:Delay(CONFIG.hitDelay, function()
            local center = obj.Location + SwingDirection() * CONFIG.reach
            if #Core.DamageInRadius(center, CONFIG.radius, "Enemy", CONFIG.damage, obj) > 0 then
                Core.HitStop(CONFIG.hitStop)
                pcall(function() StartCameraShake(CONFIG.hitShake) end) -- 플레이어 근접 적중 손맛 (Core.Shake는 일반 몹용이라 꺼져 있다)
            end
            self:End()
        end)
    end,
})

local asc -- PlayerHealth.lua가 만든 ASC. 그쪽이 리셋되면 새로 찾아 어빌리티를 다시 준다

local function Bind()
    local current = AbilitySystem.Find(obj)
    if current ~= asc then
        asc = current
        if asc then asc:GiveAbility(MeleeAttack) end
    end
    return asc
end

function BeginPlay()
    asc = nil
end

function OnReload()
    asc = nil
end

function Tick(dt)
    -- 붙은 순서에 따라 PlayerHealth의 BeginPlay가 나중일 수 있으므로 매 프레임 확인한다
    if not Bind() then return end
    if IsLeftMouseButtonPressed() then
        asc:TryActivate("Ability.Attack.Melee")
    end
end
