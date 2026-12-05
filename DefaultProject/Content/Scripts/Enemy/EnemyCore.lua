-- 적 공통 모듈: 어빌리티 시스템(GAS) 준비, 피격(경직 저항 포함), 사망, 대상 탐색, 이동, 공격 예고, 지면 발사체, 연출.
-- 사용: local Core = require("Enemy/EnemyCore")
-- require는 부른 스크립트의 environment에서 실행되고 거기서 캐시되므로, 아래 지역 변수는 액터마다 따로 있다.
--
-- ===== GAS =====
--   Core.Setup이 이 적의 ASC를 만든다 (어트리뷰트 셋 GAS/Combat.lua의 Combat.Set, 필요하면 cfg.attributeSet으로 바꾼다).
--     Health/MaxHealth ← cfg.maxHealth, MoveSpeed ← cfg.walkSpeed, Poise ← cfg.poise, AttackPower ← cfg.attackPower
--   MoveSpeed가 바뀌면 (버프·디버프 이펙트 포함) MaxWalkSpeed에 바로 반영한다.
--   경직은 GE_Stun(State.Stunned), 무적은 State.Invulnerable, 죽음은 State.Dead 태그다.
--   공격은 각 두뇌(MeleeBrain/RangedBrain/BossRobot)가 Ability로 정의해 Core.GetAbilitySystem()에 준다.
--   Core.InstallMessages()를 부르면 GetAbilitySystem/OnDamage/IsDead/Heal/OnHit 메시지를 받는다.
--
-- ===== 데미지 규약 =====
--   GAS/Combat.lua 맨 위를 본다. 요약:
--   피해 주기 : Combat.ApplyDamage(instigator, target, amount, direction) 또는 Core.DamageInRadius(...)
--               예전 방식 target:SendMessage("OnDamage", amount, instigator, direction)도 그대로 된다.
--   생존 확인 : Core.IsAlive(actor)
--   태그     : 적은 "Enemy", 플레이어는 "Player". 죽은 적은 "Enemy"를 떼고 "Dead"를 붙인다 (액터 태그).
--   게임 값   : 일반 적이 죽을 때마다 GetGameValue("EnemyKilled")를 1 올린다 (cfg.countKill = false면 안 올림).
--               cfg.healthKey가 있으면 체력 비율(0~1)을 그 이름으로 계속 써 둔다 (보스 체력바용).
--
-- 플레이어 공격 스크립트에서 쓰는 예:
--   local Core = require("Enemy/EnemyCore")
--   Core.DamageInRadius(obj.Location + obj:GetForwardVector() * 1.0, 1.2, "Enemy", 1, obj)

local AbilitySystem = require("GAS/AbilitySystem")
local Combat = require("GAS/Combat")

local Core = {}

-- true면 피해·사망·상태 변화를 로그에 남긴다 (테스트용)
Core.DEBUG = true
function Core.Log(message)
    if Core.DEBUG then print("[Enemy] " .. obj.Name .. " " .. message) end
end

local DEFAULTS = {
    maxHealth = 5,
    walkSpeed = 400.0,          -- CharacterMovement 단위(cm/s)
    detectionRadius = 25.0,     -- 이 안의 대상만 쫓는다
    loseRadius = 35.0,          -- 쫓던 대상이 이보다 멀어지면 포기
    targetTag = "Player",
    retargetInterval = 0.5,     -- 대상을 다시 찾는 간격 (초)
    hitStun = 0.35,             -- 경직이 걸렸을 때 움직이지 않는 시간 (초)
    knockback = 5.5,            -- 경직이 걸렸을 때 Launch 세기. 0이면 밀리지 않는다
    poise = 0,                  -- 경직 저항(Poise 어트리뷰트): 누적 피해가 이 값을 넘을 때만 경직·넉백. 0이면 매번
    poiseResetTime = 2.0,       -- 이 시간 동안 안 맞으면 누적 피해를 비운다
    attackPower = 1,            -- 주는 피해 배율 (AttackPower 어트리뷰트)
    attributeSet = nil,         -- 어트리뷰트 셋 (기본 Combat.Set). 보스처럼 어트리뷰트를 더할 때
    attributes = nil,           -- 어트리뷰트 셋의 초기값을 더 덮는다 (예: { WindupScale = 1 })
    deathLifeSpan = 5.0,        -- 죽고 나서 이 시간 뒤 액터를 지운다
    countKill = true,           -- 죽을 때 EnemyKilled 값을 올릴지 (보스는 false)
    healthKey = nil,            -- 체력 비율을 써 둘 게임 값 이름 (선택)
    animLock = false,           -- true면 공격·피격 애니메이션 재생 중엔 이동·회전하지 않는다 (일반 적 두뇌가 켠다. 보스는 패턴 중 이동하므로 끔)

    hitMontage = nil,           -- 피격 몽타주 경로 (선택)
    deathMontage = nil,         -- 래그돌이 안 될 때 쓸 사망 몽타주 경로 (선택)
    ragdollOnDeath = true,      -- false면 래그돌 없이 애님 블루프린트의 Death 상태(IsDead) 애니메이션으로 쓰러진다
    hitSound = nil,             -- 피격 사운드 경로 (선택)
    deathSound = nil,           -- 사망 사운드 경로 (선택)
    hitFx = nil,                -- 맞을 때 켤, 이 액터에 붙은 파티클 컴포넌트 이름 (선택, 에디터에서 붙인다)
    deathFx = nil,              -- 죽을 때 켤 파티클 컴포넌트 이름 (선택)
    hitParticle = nil,          -- 피해를 받을 때마다 맞은 자리(spec.context.hitPoint, 없으면 몸 가운데)에 띄울 파티클 에셋 경로 (선택)
    deathParticle = nil,        -- 죽을 때 몸 위치에 띄울 파티클 에셋 경로 (선택, 예: "Particles/EnemyRobotExplosion.particle")
    hitShake = 0.0,             -- 맞을 때 카메라 흔들림 세기. 0이면 안 흔든다
    deathShake = 0.0,
    deathHitStop = 0.0,         -- 죽을 때 히트스톱 시간 (초)
}

-- 예고·발사체 데칼 텍스처
Core.RING_TEXTURE = "Textures/ShockwaveRing.png"
Core.ORB_TEXTURE = "Textures/Particles/EnergyOrb.png"
Core.COLOR_DANGER = { 1.0, 0.15, 0.1, 0.85 }
Core.COLOR_WARN = { 1.0, 0.6, 0.1, 0.8 }
Core.COLOR_BOLT = { 1.0, 0.3, 0.9, 1.0 }

local atan2 = math.atan2 or math.atan

local cfg = {}
local asc = nil
local target = nil
local retargetTimer = 0.0
local poiseDamage = 0.0
local poiseTimer = 0.0
local projectiles = {}
local onDamaged, onDeath, onStagger -- 각 적 스크립트가 넘기는 콜백

-- ---------- 내부 도구 ----------

local function Horizontal(v)
    return FVector(v.x, v.y, 0.0)
end
Core.Horizontal = Horizontal

local IsAlive = Combat.IsAlive
Core.IsAlive = IsAlive

local function WriteHealth()
    if cfg.healthKey and asc then
        SetGameValue(cfg.healthKey, Core.GetHealthRatio())
    end
end

-- ---------- 연출 (모두 실패해도 적 동작은 멈추지 않는다) ----------

function Core.PlayMontage(path, rate)
    if not path then return end
    local ok, err = pcall(function()
        local graph = obj:GetAnimGraph()
        if graph then graph:PlayMontage(path, rate or 1.0) end
    end)
    if not ok then print("[EnemyCore] " .. obj.Name .. " montage failed: " .. tostring(err)) end
end

-- 애님 블루프린트의 Bool 변수를 켠다. 상태에 들어가면 블루프린트의 OnEnter가 다시 끈다.
-- 좀비·BossBull 블루프린트 공통: IsAttacking(공격), IsHit(피격), IsDead(사망). BossBull만: IsRaging(포효), IsCasting(포격)
function Core.Anim(variable)
    pcall(function()
        local graph = obj:GetAnimGraph()
        if graph then graph:SetBool(variable, true) end
    end)
end

-- 파티클 에셋을 월드에 띄운다. 만든 액터를 돌려준다 (실패하거나 path가 없으면 nil).
-- 돌려받은 액터의 Location을 옮기면 따라다닌다. lifetime 뒤에 저절로 지워진다.
function Core.SpawnFx(path, location, direction, lifetime)
    if not path then return nil end
    local actor
    local ok, err = pcall(function()
        local rotation = FRotator()
        if direction then
            rotation = FRotator(0.0, math.deg(atan2(direction.y, direction.x)), 0.0)
        end
        actor = SpawnParticle(path, location, rotation, { lifetime = lifetime or 2.0 })
    end)
    if not ok then print("[EnemyCore] particle failed: " .. tostring(err)) end
    return actor
end

function Core.PlaySound(path, location, volume, pitch)
    if not path then return end
    -- 엔진 함수는 부른 스크립트의 environment로 액터를 찾으므로 pcall에 직접 넘기지 말고 함수로 감싼다
    pcall(function() PlaySoundAtLocation(path, location or obj.Location, volume or 1.0, pitch or 1.0) end)
end

-- 이 액터에 붙은 파티클(또는 다른) 컴포넌트를 처음부터 다시 켠다.
function Core.ActivateFx(componentName)
    if not componentName then return end
    pcall(function()
        local component = GetComponentByName(componentName)
        if component then component:Activate(true) end
    end)
end

function Core.Shake(scale)
    if scale and scale > 0.0 then pcall(function() StartCameraShake(scale) end) end
end

function Core.HitStop(duration, dilation)
    if duration and duration > 0.0 then pcall(function() StartHitStop(duration, dilation or 0.05) end) end
end

local function GroundAt(location)
    local hit = RaycastGround(location + FVector(0, 0, 3.0), FVector(0, 0, -1), 10.0)
    return hit and hit.Position or location
end
Core.GroundAt = GroundAt

local function DownRotation()
    local rotation = FRotator()
    rotation:LookDirection(FVector(0, 0, -1))
    return rotation
end

-- 바닥 데칼 하나를 띄운다. 만든 데칼 액터를 돌려준다 (실패하면 nil).
-- fade = { delay, fadeIn, visible, fadeOut }
function Core.SpawnGroundDecal(center, radius, lifetime, color, texture, fade)
    local decal
    local ok, err = pcall(function()
        decal = SpawnActor("DecalActor", GroundAt(center) + FVector(0, 0, 0.5), DownRotation(), { lifetime = lifetime })
        if not decal then return end
        color = color or Core.COLOR_DANGER
        decal:SetDecalTexture(texture or Core.RING_TEXTURE, color[1], color[2], color[3], color[4])
        decal:SetDecalSize(FVector(2.0, radius * 2.0, radius * 2.0))
        fade = fade or { 0.0, lifetime * 0.3, lifetime * 0.7, 0.0 }
        decal:SetDecalFade(fade[1], fade[2], fade[3], fade[4])
    end)
    if not ok then print("[EnemyCore] decal failed: " .. tostring(err)) end
    return decal
end

-- 원형 공격 예고: 바깥 고리(범위)와 안에서 커지는 고리(남은 시간)를 함께 보여 준다.
function Core.ShowTelegraph(center, radius, duration, color)
    color = color or Core.COLOR_DANGER
    Core.SpawnGroundDecal(center, radius, duration, color, Core.RING_TEXTURE, { 0.0, 0.1, duration - 0.1, 0.0 })
    -- 커지는 안쪽 고리: 단계별로 작은 고리를 띄워 차오르는 느낌을 낸다
    local steps = 3
    for i = 1, steps do
        local delay = duration * (i - 1) / steps
        local inner = radius * i / (steps + 1)
        Core.SpawnGroundDecal(center, inner, duration, { color[1], color[2], color[3], color[4] * 0.6 },
            Core.RING_TEXTURE, { delay, 0.05, math.max(0.0, duration - delay - 0.05), 0.0 })
    end
end

-- 직선 공격 예고: 시작점에서 방향으로 length만큼 작은 고리를 늘어놓는다.
function Core.ShowLineTelegraph(from, direction, length, width, duration, color)
    direction = Horizontal(direction):Normalize()
    local count = math.max(2, math.floor(length / (width * 1.2)))
    for i = 0, count do
        local point = from + direction * (length * i / count)
        Core.SpawnGroundDecal(point, width * 0.5, duration, color or Core.COLOR_WARN, Core.RING_TEXTURE,
            { duration * 0.4 * i / count, 0.1, duration * (1.0 - 0.4 * i / count) - 0.1, 0.0 })
    end
end

-- ---------- 설정 ----------

local OnDamaged, Die -- 아래 피해·사망 절에서 정의한다

-- config의 값이 기본값을 덮고, SpawnActor의 args가 다시 그 위를 덮는다 (스포너가 웨이브별로 체력을 올리는 등).
-- callbacks: { onDamaged = function(amount, instigator, direction) end,
--              onStagger = function() end,       -- 경직이 걸렸을 때
--              onDeath = function(instigator) end }
-- ASC를 새로 만든다. 두뇌는 그 뒤에 Core.GetAbilitySystem()에 어빌리티를 준다.
function Core.Setup(config, callbacks)
    cfg = {}
    for k, v in pairs(DEFAULTS) do cfg[k] = v end
    for k, v in pairs(config or {}) do cfg[k] = v end
    local args = GetSpawnArgs()
    if type(args) == "table" then
        for k, v in pairs(args) do cfg[k] = v end
    end

    callbacks = callbacks or {}
    onDamaged = callbacks.onDamaged
    onStagger = callbacks.onStagger
    onDeath = callbacks.onDeath

    Core.ClearProjectiles()
    if asc then asc:CancelAllAbilities() end
    target = nil
    retargetTimer = 0.0
    poiseDamage = 0.0
    poiseTimer = 0.0

    local values = {
        MaxHealth = cfg.maxHealth,
        Health = cfg.maxHealth,
        MoveSpeed = cfg.walkSpeed,
        Poise = cfg.poise,
        AttackPower = cfg.attackPower,
    }
    for k, v in pairs(cfg.attributes or {}) do values[k] = v end
    asc = AbilitySystem.New(obj, { attributeSet = cfg.attributeSet or Combat.Set, values = values })
    asc:On("AttributeChanged", function(name, value)
        if name == "MoveSpeed" then
            Core.SetWalkSpeed(value)
        elseif name == "Health" or name == "MaxHealth" then
            WriteHealth()
        end
    end)
    asc:On("Damaged", OnDamaged)
    asc:On("Died", Die)
    -- 피격 연출 (GE_Damage의 Cue.Hit). 죽는 타격에도 나온다
    asc:RegisterCue("Cue.Hit", function()
        Core.PlaySound(cfg.hitSound)
        Core.ActivateFx(cfg.hitFx)
        Core.Shake(cfg.hitShake)
    end)

    obj:AddTag("Enemy")
    obj:RemoveTag("Dead")
    Core.SetWalkSpeed(asc:Get("MoveSpeed"))
    Core.Log("ready at " .. tostring(obj.Location))
    WriteHealth()
    return cfg
end

function Core.Config() return cfg end
function Core.GetAbilitySystem() return asc end

-- GetAbilitySystem / OnDamage / IsDead / Heal (GAS/Combat.lua)와 OnHit(기존 C++ 총알)을 이 스크립트의 메시지로 받는다.
-- 두뇌 스크립트 본문에서 한 번 부른다.
function Core.InstallMessages()
    Combat.InstallMessages(Core.GetAbilitySystem)
    function OnHit(other)
        Core.HandleHit(other)
    end
end

-- ---------- 상태 조회·변경 ----------

function Core.IsDead() return asc == nil or asc:HasTag("State.Dead") end
function Core.GetHealth() return asc and asc:Get("Health") or 0 end
function Core.GetMaxHealth() return asc and asc:Get("MaxHealth") or 0 end
function Core.GetHealthRatio()
    local max = Core.GetMaxHealth()
    return max > 0 and Core.GetHealth() / max or 0
end
function Core.IsStunned() return asc ~= nil and asc:HasTag("State.Stunned") end
function Core.GetTarget() return target end
function Core.SetInvulnerable(value) if asc then asc:SetLooseTag("State.Invulnerable", value) end end
function Core.IsInvulnerable() return asc ~= nil and asc:HasTag("State.Invulnerable") end
-- 애님 블루프린트에서 이 상태들을 재생(또는 블렌딩)하는 동안은 이동·회전하지 않는다.
-- 공격·피격 클립이 어빌리티(windup+recover)보다 길 때 동작 도중에 플레이어 쪽으로 돌거나 미끄러지는 것을 막는다.
local LOCKING_ANIM_STATES = { "Attack", "Hit", "GetHitF", "Cast", "Rage", "Fire" }

function Core.IsAnimLocked()
    if not cfg or not cfg.animLock then return false end
    local locked = false
    pcall(function()
        local graph = obj:GetAnimGraph()
        if not graph then return end
        for _, name in ipairs(LOCKING_ANIM_STATES) do
            if graph:IsStateActive(name) then locked = true; return end
        end
    end)
    return locked
end

-- 경직·공격 중단 뒤 멈춤·어빌리티 실행 중·공격/피격 애니메이션 재생 중이면 true (두뇌가 이동·새 행동을 쉬는 때)
function Core.IsBusy()
    return asc == nil or asc:HasAnyTags({ "State.Dead", "State.Stunned", "State.Recovering" }) or asc:IsAnyAbilityActive()
        or Core.IsAnimLocked()
end

-- MaxWalkSpeed를 바로 바꾼다. 오래 유지할 속도는 MoveSpeed 어트리뷰트(이펙트)로 바꾸는 편이 낫다
function Core.SetWalkSpeed(speed)
    pcall(function() obj:SetMaxWalkSpeed(speed) end)
end

-- 공격이 끊긴 뒤 seconds초 동안 State.Recovering (두뇌가 쉬는 시간)
function Core.Recover(seconds)
    if asc and seconds and seconds > 0.0 then
        asc:ApplyEffectToSelf(Combat.RecoverEffect, { setByCaller = { Duration = seconds } })
    end
end

-- ---------- 피해·사망 ----------

Die = function(spec)
    local instigator = spec and spec.instigator
    Core.Log("died")
    target = nil
    asc:CancelAllAbilities()
    asc:RemoveAllEffects()
    obj:RemoveTag("Enemy")
    obj:AddTag("Dead")
    Core.ClearProjectiles()
    pcall(function() obj:StopMovement() end)
    pcall(function() obj:CancelNavigationMove() end)

    Core.Anim("IsDead")
    local ragdoll = false
    if cfg.ragdollOnDeath then
        pcall(function() ragdoll = obj:StartRagdoll() end)
    end
    if not ragdoll then
        Core.PlayMontage(cfg.deathMontage)
    end
    Core.PlaySound(cfg.deathSound)
    Core.ActivateFx(cfg.deathFx)
    Core.SpawnFx(cfg.deathParticle, obj.Location, nil, 3.0)
    Core.Shake(cfg.deathShake)
    Core.HitStop(cfg.deathHitStop)

    if cfg.countKill then
        SetGameValue("EnemyKilled", GetGameValue("EnemyKilled", 0) + 1)
    end
    WriteHealth()
    if onDeath then onDeath(instigator) end
    obj:SetLifeSpan(cfg.deathLifeSpan)
end

-- 경직: GE_Stun을 건다. 슈퍼아머(State.SuperArmor)면 안 걸리고 넉백도 없다.
-- State.Stunned가 붙으면 cancelOnTags에 그 태그가 있는 어빌리티(공격 예고 등)는 저절로 취소된다.
local function Stagger(instigator, direction)
    if not asc:ApplyEffectToSelf(Combat.StunEffect, { setByCaller = { Duration = cfg.hitStun } }) then
        return
    end
    poiseDamage = 0.0
    if cfg.knockback > 0.0 then
        local push = direction
        if not push and instigator and instigator:IsValid() then
            push = obj.Location - instigator.Location
        end
        if push then
            push = Horizontal(push):Normalize()
            if push:Length() > 0.0 then
                pcall(function() obj:Launch((push + FVector(0, 0, 0.25)):Normalize(), cfg.knockback) end)
            end
        end
    end
    Core.Anim("IsHit")
    Core.PlayMontage(cfg.hitMontage)
    if onStagger then onStagger() end
end

-- ASC의 Damaged 이벤트 (GE_Damage가 들어온 뒤). 죽는 타격이면 이어서 Died가 온다.
OnDamaged = function(amount, spec)
    local instigator = spec.instigator
    local direction = spec.context and spec.context.direction
    Core.Log(string.format("took %s damage, hp %s/%s", tostring(amount), tostring(asc:Get("Health")),
        tostring(asc:Get("MaxHealth"))))
    if instigator and instigator:IsValid() and instigator:HasTag(cfg.targetTag) then
        target = instigator -- 맞으면 때린 쪽을 바로 노린다
    end
    if cfg.hitParticle then
        -- 맞은 자리에서 때린 쪽으로 튀도록 방향을 뒤집는다 (죽는 타격에도 띄운다)
        local at = (spec.context and spec.context.hitPoint) or (obj.Location + FVector(0, 0, 0.3))
        local facing = direction and (direction * -1.0) or nil
        Core.SpawnFx(cfg.hitParticle, at, facing, 1.5)
    end
    if asc:Get("Health") <= 0 then return end

    poiseDamage = poiseDamage + amount
    poiseTimer = cfg.poiseResetTime
    if poiseDamage > asc:Get("Poise") then
        Stagger(instigator, direction)
    end
    if onDamaged then onDamaged(amount, instigator, direction) end
end

-- 이 적이 피해를 받는다 (GE_Damage). 들어가면 true, 죽었거나 무적이면 nil.
function Core.ApplyDamage(amount, instigator, direction)
    return Combat.ApplyDamage(instigator, obj, amount, direction) or nil
end

-- 바닥 원 안(수평 거리 radius, 높이 차 height 이내)의 tag 액터 목록. 바닥 예고 데칼과 판정이 일치한다.
Core.DEFAULT_HEIGHT = 3.0
function Core.FindInCylinder(center, radius, tag, height)
    height = height or Core.DEFAULT_HEIGHT
    local result = {}
    for _, actor in ipairs(FindActorsInRadius(center, radius + height, tag)) do
        local offset = actor.Location - center
        if Horizontal(offset):Length() <= radius and math.abs(offset.z) <= height then
            result[#result + 1] = actor
        end
    end
    return result
end

-- 바닥 원 안의 tag 액터 모두에게 피해(GE_Damage)를 준다. 피해를 받은 액터 목록을 돌려준다.
-- 적·플레이어 어느 스크립트에서나 쓸 수 있다.
function Core.DamageInRadius(center, radius, tag, amount, instigator, height)
    local hit = {}
    for _, actor in ipairs(Core.FindInCylinder(center, radius, tag, height)) do
        if actor:IsValid() and (not instigator or actor.UUID ~= instigator.UUID) then
            local direction = Horizontal(actor.Location - center)
            if Combat.ApplyDamage(instigator, actor, amount, direction) then
                hit[#hit + 1] = actor
            end
        end
    end
    return hit
end

-- 플레이어의 기존 C++ 총알(ProjectileActor)은 Lua 적을 모르므로, 물리 충돌(OnHit)로 들어온 총알을 피해로 바꾼다.
-- 각 적의 OnHit(other)에서 부른다. 같은 총알은 풀에서 재사용되므로 짧은 간격으로만 중복을 막는다.
local recentHits = {}
local BULLET_DAMAGE = 1
local BULLET_HIT_INTERVAL = 0.25

local function IsBullet(actor)
    return actor:HasComponent("UProjectileMovementComponent") or actor:HasComponent("ProjectileMovementComponent")
end

function Core.HandleHit(other)
    if Core.IsDead() or not other or not other:IsValid() or not IsBullet(other) then return end
    local now = GetTime()
    local last = recentHits[other.UUID]
    if last and now - last < BULLET_HIT_INTERVAL then return end
    recentHits[other.UUID] = now
    Core.ApplyDamage(BULLET_DAMAGE, nil, other.Velocity)
end

-- ---------- 지면 발사체 ----------
-- 바닥을 미끄러지는 데칼 구체. 이 적의 Tick(Core.Tick)이 움직이고 판정한다.
-- spec = { from, direction, speed, radius, damage, lifetime, color, texture }
function Core.FireGroundProjectile(spec)
    local direction = Horizontal(spec.direction):Normalize()
    if direction:Length() <= 0.0 then return end
    local lifetime = spec.lifetime or 3.0
    local radius = spec.radius or 0.6
    local decal = Core.SpawnGroundDecal(spec.from, radius, lifetime + 0.2, spec.color or Core.COLOR_BOLT,
        spec.texture or Core.ORB_TEXTURE, { 0.0, 0.05, lifetime + 0.2, 0.0 })
    if not decal then return end
    projectiles[#projectiles + 1] = {
        decal = decal,
        position = spec.from,
        direction = direction,
        speed = spec.speed or 8.0,
        radius = radius,
        damage = spec.damage or 1,
        remaining = lifetime,
        groundTimer = 0.0,
        groundZ = GroundAt(spec.from).z,
        -- 선택: 따라다니는 궤적 파티클(trail)과 맞았을 때 파티클(impact). trailHeight는 바닥에서의 높이
        trail = Core.SpawnFx(spec.trail, spec.from, direction, lifetime + 0.8),
        trailHeight = spec.trailHeight or 0.8,
        impact = spec.impact,
    }
end

function Core.ClearProjectiles()
    for _, p in ipairs(projectiles) do
        if p.decal and p.decal:IsValid() then p.decal:Destroy() end
    end
    projectiles = {}
end

local function UpdateProjectiles(dt)
    for i = #projectiles, 1, -1 do
        local p = projectiles[i]
        p.remaining = p.remaining - dt
        p.position = p.position + p.direction * (p.speed * dt)
        -- 바닥 높이는 가끔만 다시 잰다
        p.groundTimer = p.groundTimer - dt
        if p.groundTimer <= 0.0 then
            p.groundTimer = 0.1
            p.groundZ = GroundAt(p.position).z
        end
        local alive = p.remaining > 0.0 and p.decal:IsValid()
        if alive then
            p.decal.Location = FVector(p.position.x, p.position.y, p.groundZ + 0.5)
            if p.trail and p.trail:IsValid() then
                p.trail.Location = FVector(p.position.x, p.position.y, p.groundZ + p.trailHeight)
            end
            local probe = FVector(p.position.x, p.position.y, p.groundZ + 1.0)
            if #Core.DamageInRadius(probe, p.radius + 0.3, cfg.targetTag, p.damage, obj, 2.0) > 0 then
                alive = false
                Core.SpawnFx(p.impact, FVector(p.position.x, p.position.y, p.groundZ + p.trailHeight), p.direction, 1.5)
            end
        end
        -- 궤적 파티클은 멈춘 자리에서 남은 입자만 사라지고, lifetime이 지나면 지워진다
        if not alive then
            if p.decal:IsValid() then p.decal:Destroy() end
            table.remove(projectiles, i)
        end
    end
end

-- ---------- 대상 탐색·이동 ----------

-- 살아 있는 가장 가까운 대상을 고른다. 쫓던 대상은 loseRadius까지 유지한다.
function Core.UpdateTarget(dt)
    if Core.IsDead() then return nil end
    retargetTimer = retargetTimer - dt
    if target and (not IsAlive(target) or Core.DistanceTo(target) > cfg.loseRadius) then
        target = nil
    end
    if target or retargetTimer > 0.0 then return target end

    retargetTimer = cfg.retargetInterval
    for _, actor in ipairs(FindActorsInRadius(obj.Location, cfg.detectionRadius, cfg.targetTag)) do
        if actor.UUID ~= obj.UUID and IsAlive(actor) then
            target = actor
            break
        end
    end
    return target
end

function Core.DistanceTo(actor)
    return Horizontal(actor.Location - obj.Location):Length()
end

function Core.DirectionTo(location)
    return Horizontal(location - obj.Location):Normalize()
end

function Core.FaceLocation(location)
    local d = Horizontal(location - obj.Location)
    if d:Length() < 0.001 then return end
    obj.Rotation = FRotator(0.0, math.deg(atan2(d.y, d.x)), 0.0)
end

function Core.FaceDirection(direction)
    Core.FaceLocation(obj.Location + direction)
end

function Core.MoveToward(location, scale)
    local d = Horizontal(location - obj.Location)
    if d:Length() < 0.001 then return end
    Core.FaceLocation(location)
    obj:AddMovementInput(d:Normalize(), scale or 1.0)
end

-- 바라보는 방향은 그대로 두고 direction으로 움직인다 (뒷걸음질·옆걸음)
function Core.MoveInDirection(direction, scale)
    local d = Horizontal(direction)
    if d:Length() < 0.001 then return end
    obj:AddMovementInput(d:Normalize(), scale or 1.0)
end

function Core.Stop()
    pcall(function()
        if obj:IsOnGround() then obj:StopMovement() end
    end)
end

-- ASC(이펙트 시간·어빌리티)·경직 저항·발사체를 갱신한다. 각 적의 Tick 맨 앞에서 부른다 (죽은 뒤에도 불러도 된다).
function Core.Tick(dt)
    if asc then asc:Tick(dt) end
    -- 동작 중에는 남은 속도로 미끄러지며 이동 방향으로 도는 것도 막는다
    if asc and not asc:HasTag("State.Dead") and Core.IsAnimLocked() then Core.Stop() end
    if poiseTimer > 0.0 then
        poiseTimer = poiseTimer - dt
        if poiseTimer <= 0.0 then poiseDamage = 0.0 end
    end
    if #projectiles > 0 then UpdateProjectiles(dt) end
end

return Core
