-- 메카(AMechaCharacter, C++)를 Lua GAS에 잇는 다리. C++ 생성자가 모든 메카에 ScriptComponent("MechaGASScript")로 붙인다.
--
-- ===== 체력 =====
--   진짜 체력은 C++ MechaHealthComponent에 있다 (배리어 흡수·메카 HUD·파괴 연출이 그쪽을 본다).
--   ASC의 Health/MaxHealth는 그 값을 CONFIG.maxHealth 기준으로 줄인 거울이다 (기본: C++ 1000 = GAS 40, 1 GAS = 25 C++).
--   GE_Damage가 들어오면 MechaSet의 PostExecute가 C++로 넘긴다 (ApplyMechaPointDamage: 배리어가 있으면 배리어가 먼저 받는다).
--   C++ 쪽에서 깎이거나 수리된 체력도 매 Tick 다시 맞춘다. C++ 체력이 0이면 State.Dead + Died.
--
-- ===== 피해 주기 =====
--   메카 검·검기(C++)는 Lua 적이 단 받개(EnemyCore: AddMechaHitReceiver)를 친다 → 적의 OnMechaHit → Combat.ApplyDamage(메카, 적, raw).
--   GE_Damage가 raw × 메카 AttackPower(CONFIG.attackPower)로 바꾼다. 기본 0.1: 검 한 번 25 → 2.5, 3단 차지 75 → 7.5.
--   맞는 적 ASC의 mechaDamageTaken(EnemyCore 설정, 잡몹 기본 4, 보스 1)을 더 곱한다: 검 한 번이 잡몹에겐 10이라 한 방에 쓸린다.
--   AttackPower를 올리는 버프 이펙트를 메카 ASC에 걸면 메카의 모든 공격이 세진다.
--
-- ===== 어빌리티 (이름은 프로젝트 전체에서 고유) =====
--   MechaMelee       Ability.Mecha.Melee        C++ 근접 콤보가 도는 동안 (State.Attacking)
--   MechaChargeSlash Ability.Mecha.ChargeSlash  우클릭 차지·차지 베기 동안 (State.Attacking)
--   MechaQuickBoost  Ability.Mecha.QuickBoost   퀵 부스트 시작 CONFIG.dodgeTime초 동안 State.Invulnerable (회피)
--   MechaAssault     Ability.Mecha.Assault      돌진(어설트 부스트) 중 부딪힌 적에게 들이받기 피해
--   MechaBarrier     Ability.Mecha.Barrier      배리어 키 → TryDeployMechaBarrier. 배리어가 있는 동안 State.Barrier
--   MechaLanding     Ability.Mecha.Landing      Event.Mecha.Landed 이벤트로 발동: 착지 충격파 (Mecha/MechaDrop.lua가 보낸다)
--   C++ 입력이 실제 공격을 돌리고, 이 스크립트가 매 Tick 그 상태를 읽어 어빌리티를 켜고 끈다.
--
-- ===== 플레이어일 때만 =====
--   조종 중인 폰일 때만 "Player" 태그를 달고 PlayerHealth / PlayerMaxHealth / PlayerDead를 쓴다
--   (떨어져 내려와 타기 전의 빈 메카를 적이 노리지 않게). 죽으면 "GameFlow" 액터에 OnPlayerDead를 보낸다.
--
-- ===== 기절 (보스 강공격) =====
--   보스 강공격(골렘 내려찍기·도약·돌진 끝 휘두르기 등, 로봇 보스 내려찍기·돌진)이 맞으면 Core.StunMecha가 GE_Stun(State.Stunned)을 건다.
--   ASC에 mechaStaggerable = true를 달아 두어 그 함수가 메카만 고른다.
--   State.Stunned가 붙으면 C++ SetMechaStunned(남은 시간): 이동·공격·부스트·배리어 입력이 잠기고 하던 공격·돌진이 끊기며
--   기절 애니메이션(움찔 → 무릎 꺾여 숙임 → 휘청 → 고개 털고 일어남)이 돈다. 몸 곳곳에서 불꽃이 튄다.
--   기절 중 또 맞아 길어지면 C++에도 늘린 시간을 다시 보낸다. 풀리면 CONFIG.stunGuard초 GE_MechaStunGuard(State.SuperArmor)라
--   연달아 묶이지 않는다 (GE_Stun은 State.SuperArmor에 막힌다).
--
-- ===== 파괴 연출 =====
--   죽으면 몸 곳곳(관절)에서 작은 폭발이 이어지다가(CONFIG.deathPops) deathBlastAt초에 큰 폭발 + 충격파 + 그을음 자국,
--   그 뒤 잔해에서 연기·불꽃이 잠시 튄다. 몸은 C++ 피격 애니메이션의 파괴 자세(주저앉음)로 남는다.
--   조종 중이던 메카면 카메라가 잔해 둘레에서 가장 트인 쪽(벽·천장·보스 캡슐을 피해)으로 물러나 폭발을 비추고,
--   날아가는 잔해를 계속 따라간다 (StartDeathCamera / UpdateDeathCamera).

local AbilitySystem = require("GAS/AbilitySystem")
local Attributes = require("GAS/Attributes")
local Ability = require("GAS/Ability")
local Combat = require("GAS/Combat")
local Effect = require("GAS/Effect")
local EnemyCore = require("Enemy/EnemyCore")   -- 파티클·바닥 자국 도우미만 쓴다
local Radio = require("Story/Radio")

local CONFIG = {
    maxHealth = 40,             -- GAS 기준 최대 체력 (C++ 최대 체력이 이 값으로 줄어든다). 보스 강타 3 → 열세 대 남짓
    attackPower = 0.1,          -- 메카 C++ 피해(검 25) → GAS 피해 배율
    invulnerableTime = 0.4,     -- 맞은 뒤 무적
    dodgeTime = 0.3,            -- 퀵 부스트 회피 무적
    ramRadius = 2.6,            -- 돌진 들이받기 반경 (m)
    ramHeight = 3.0,
    ramDamage = 30,             -- 돌진 들이받기 raw 피해 (× AttackPower)
    ramStun = 0.6,
    landingRadius = 8.0,        -- 착지 충격파 기본 반경 (이벤트 payload.radius로 덮어쓴다)
    landingDamage = 60,         -- 가운데 raw 피해. 가장자리로 갈수록 40%까지 줄어든다
    landingStun = 2.0,          -- 날아갔다 떨어져 일어나기까지
    landingLaunchNear = 24.0,   -- 가운데 적을 날려 보내는 세기 (LaunchCharacter)
    landingLaunchFar = 13.0,    -- 가장자리 세기
    landingLaunchUp = 0.8,      -- 날아가는 방향의 위쪽 성분 (수평 1 기준)
    landingDamageDelay = 0.35,  -- 날아오른 뒤 피해 (죽으면 공중에서 래그돌)
    hitShake = 0.2,
    assaultShake = 0.25,        -- 돌진으로 적을 들이받을 때 흔들림
    hitStop = 0.04,
    knockbackFrom = 2.0,        -- 한 번에 이만큼 이상 잃으면 (보스 강공격) 맞은 방향으로 밀려난다
    knockbackPower = 3.0,       -- Launch 세기 = knockbackPower + 잃은 체력 × knockbackPerDamage (최대 knockbackMax)
    knockbackPerDamage = 0.7,   -- 보스 강타(3)에 1m 남짓. 더 세면 벽을 등졌을 때 카메라가 메카 안으로 들어간다
    knockbackMax = 6.0,

    -- 기절 (보스 강공격). 길이는 보스 스크립트가 정한다 (BossGolem cfg.mechaStun, BossRobot slamMechaStun/chargeMechaStun)
    stunGuard = 1.5,            -- 기절이 풀린 뒤 다시 기절하지 않는 시간
    stunStartFx = { "Particles/EnemyDroneImpact.particle", "Particles/BulletHitMech.particle" },
    stunSparkFx = "Particles/BulletHitMech.particle",   -- 기절 중 몸 곳곳에서 튀는 불꽃
    stunSparkInterval = 0.28,
    stunSparkBones = { "HD_Neck", "BD_Spine2", "AL_LeftArm", "AR_RightArm", "AL_LeftForeArm", "AR_RightForeArm" },
    stunShake = 0.35,
    stunHitStop = 0.08,

    -- 파괴 연출 (시각은 죽은 뒤 초)
    deathPops = {               -- 관절에서 터지는 작은 폭발
        { time = 0.00, bone = "BD_Spine2" },
        { time = 0.30, bone = "AR_RightArm" },
        { time = 0.55, bone = "LG_LeftUpLeg" },
        { time = 0.80, bone = "HD_Neck" },
        { time = 1.00, bone = "AL_LeftArm" },
        { time = 1.15, bone = "LG_RightUpLeg" },
    },
    deathPopFx = { "Particles/EnemyMechImpact.particle", "Particles/BulletHitMech.particle" },
    deathPopShake = 0.25,
    deathBlastAt = 1.45,        -- 큰 폭발
    deathBlastFx = { "Particles/EnemyRobotExplosion.particle", "Particles/EnemyToiletMechSmash.particle" },
    deathBlastRingFx = "Particles/BoostShockwave.particle",
    deathBlastShake = 1.1,
    deathBlastHitStop = 0.12,
    deathScorchRadius = 4.5,
    deathSmokeFx = "Particles/BulletHitMech.particle",  -- 잔해에서 튀는 불꽃
    deathSmokeUntil = 4.5,
    deathSmokeInterval = 0.35,
    deathSound = "Sounds/Weapons_Rifle_Noise-Exterior-Close_01.WAV",
    deathCamDistance = 9.0,     -- 조종 중이던 메카가 터지면 카메라가 잔해에서 이만큼 물러나 내려다본다 (벽에 막히면 덜)
    deathCamHeight = 0.18,      -- 물러나는 방향의 위쪽 비율 (높으면 천장 위로 나간다: 천장은 Visibility 레이에 안 걸린다)
    deathCamBlend = 0.6,
    deathCamFollow = 0.18,      -- 잔해를 따라가는 부드러움 (초, 작을수록 바짝 붙는다)

    -- 스킬 (1·2·3번 키, MechaController.lua → SendMessage("ActivateMechaSkill", 번호, 카메라 yaw)).
    -- 땅에 서 있고 다른 공격·차지·돌진 중이 아닐 때만 쓴다. 도는 동안 State.Attacking + State.SuperArmor(기절 면역),
    -- 이동·근접·차지·돌진 베기 입력이 막히고 C++ 절차적 동작(PlayMechaSkillPose)이 돈다. 시각(at·hits)은 그 동작에 맞춘 값이다.
    -- 피해는 raw × 메카 AttackPower(0.1) × 맞는 적의 mechaDamageTaken(잡몹 4, 보스 1)
    skills = {
        {   -- 1: 회전 베기 — 칼을 옆으로 뻗고 두 바퀴 돌며 주변을 두 번 벤다
            name = "MechaSkillWhirl", duration = 1.1, cooldown = 5.0,
            radius = 8.5, damage = 40, hits = { 0.38, 0.78 }, stun = 0.6, launch = 8.0, up = 0.35,
            fx = { "Particles/BoostShockwave.particle", "Particles/EnemyWarriorSlash.particle" }, fxScale = 2.6,
            sound = "Sounds/Enemy/SwingHammer.wav", shake = 0.25,
        },
        {   -- 2: 대지 강타 — 칼을 치켜들었다 땅을 내리찍어 넓은 충격파로 적을 날려 보낸다
            name = "MechaSkillSlam", duration = 1.3, cooldown = 9.0,
            radius = 12.0, damage = 75, at = 0.52, stun = 1.6, launch = 22.0, up = 0.9, edge = 0.5,
            fx = { "Particles/MechaDropShockwave.particle", "Particles/BoostShockwave.particle", "Particles/EnemyToiletMechSmash.particle" },
            fxScale = 2.2, windSound = "Sounds/Enemy/SwingHammer.wav", sound = "Sounds/Enemy/HeavyImpact.wav", shake = 0.7, hitStop = 0.08,
        },
        {   -- 3: 검풍 난무 — 사선 내려베기 → 올려베기 → 두 손 내려찍기 → 크게 휘감는 마무리.
            -- 동작·검 궤적은 C++(UMechaAnimInstance Skill3Keys)이 그린다. hits 시각은 그 베기들의 한가운데에 맞춘다
            name = "MechaSkillTempest", duration = 1.65, cooldown = 7.0,
            damage = 32, finalDamage = 55, stun = 0.4, launch = 6.0, finalLaunch = 14.0, up = 0.3,
            hits = {
                { at = 0.24, range = 13.0, angle = 130.0 },                -- 사선 내려베기
                { at = 0.54, range = 13.0, angle = 130.0 },                -- 올려베기
                { at = 0.84, range = 16.0, angle = 70.0, chop = true },    -- 내려찍기: 좁고 길게, 땅에 충격파
                { at = 1.22, range = 16.0, angle = 220.0 },                -- 마무리 휘감기: 앞쪽 거의 전부
            },
            chopFx = { "Particles/BoostShockwave.particle", "Particles/EnemyToiletMechSmash.particle" }, chopFxScale = 1.4,
            finalFx = { "Particles/BoostShockwave.particle" }, finalFxScale = 2.0,
            sound = "Sounds/Enemy/SwingBlade.wav", chopSound = "Sounds/Enemy/HeavyImpact.wav", shake = 0.18,
        },
    },
}

local asc
local scale = 50.0              -- C++ 체력 / GAS 체력
local isPlayer = false
local lastSpec
local hitId = 0
local state = {}                -- 이번 Tick의 C++ 메카 상태
local death                     -- 파괴 연출 진행 { time, pop, blasted, smoke }
local deathCam                  -- 파괴 때 띄운 카메라 액터
local stun                      -- 기절 중 { sent = C++에 보낸 남은 시간, spark = 다음 불꽃까지 }

-- 기절이 풀린 뒤 잠깐 State.SuperArmor (GE_Stun이 막힌다)
local StunGuardEffect = Effect.Duration({
    name = "GE_MechaStunGuard",
    duration = { setByCaller = "Duration", default = 1.5 },
    grantedTags = { "State.SuperArmor" },
    applicationBlocked = { "State.Dead" },
})

-- ---------- C++ 체력과 맞추기 ----------

local function ReadDefense()
    local ok, health, maxHealth, destroyed, cooldown, barrierHealth, barrierRemaining = pcall(function()
        return obj:GetMechaDefenseState()
    end)
    if not ok or not health then return nil end
    return health, maxHealth, destroyed, cooldown, barrierHealth, barrierRemaining
end

local function Publish()
    if not isPlayer or not asc then return end
    SetGameValue("PlayerHealth", asc:Get("Health"))
    SetGameValue("PlayerMaxHealth", asc:Get("MaxHealth"))
    SetGameValue("PlayerDead", asc:HasTag("State.Dead") and 1 or 0)
end

-- C++ 체력을 ASC Health로 옮긴다. checkDeath가 false면 State.Dead·Died는 다음 Sync로 미룬다
local function Sync(checkDeath)
    if not asc then return end
    local health, maxHealth, destroyed = ReadDefense()
    if not health then return end
    scale = math.max(maxHealth or 1, 1) / CONFIG.maxHealth
    local mirrored = math.max(0, health) / scale
    if math.abs(asc:GetBase("Health") - mirrored) > 0.0001 then asc:SetBase("Health", mirrored) end
    if checkDeath ~= false and (destroyed or health <= 0) and not asc:HasTag("State.Dead") then
        asc:AddLooseTag("State.Dead")
        asc:Emit("Died", lastSpec)
    end
end

local function ForwardDamage(magnitude, spec)
    local instigator = spec and spec.instigator
    if instigator and not instigator:IsValid() then instigator = nil end
    local center = obj.Location + FVector(0, 0, 1.5)
    local origin
    if instigator then
        origin = instigator.Location + FVector(0, 0, 1.0)
    else
        local direction = spec and spec.context and spec.context.direction
        origin = direction and (center - direction * 5.0) or (center + FVector(0, 0, 5.0))
    end
    hitId = hitId + 1
    pcall(function()
        obj:ApplyMechaPointDamage(instigator or obj, magnitude * scale, origin, center, 7000000 + hitId)
    end)
end

local MechaSet = Attributes.Extend(Combat.Set, nil, function(set, attribute, magnitude, spec)
    if attribute == "Damage" then
        if magnitude <= 0 or set:HasTag("State.Dead") then return end
        lastSpec = spec
        local before = ReadDefense() or 0
        ForwardDamage(magnitude, spec)
        local after = ReadDefense() or before
        local lost = (before - after) / scale
        Sync(false)
        if lost > 0 then
            set:Emit("Damaged", lost, spec)
        else
            set:Emit("Blocked", magnitude, spec)   -- 배리어가 받았다
        end
        Sync() -- 0이 됐으면 Damaged 다음에 Died
    elseif attribute == "Healing" then
        if magnitude <= 0 or set:HasTag("State.Dead") then return end
        pcall(function() obj:RepairMecha(magnitude * scale) end)
        Sync()
        set:Emit("Healed", magnitude, spec)
    end
end)

-- ---------- 어빌리티 ----------

local function Horizontal(v) return FVector(v.x, v.y, 0) end

local function EnemiesNear(center, radius, height)
    local list = {}
    for _, actor in ipairs(GetActorsWithTag("Enemy")) do
        if actor:IsValid() and Combat.IsAlive(actor) then
            local offset = actor.Location - center
            if math.abs(offset.z) <= height and Horizontal(offset):Length() <= radius then
                list[#list + 1] = actor
            end
        end
    end
    return list
end

local MechaMelee = Ability.Define({
    name = "MechaMelee",
    tags = { "Ability.Mecha.Melee" },
    activationBlocked = { "State.Dead" },
    activationOwnedTags = { "State.Attacking" },
    OnTick = function(self)
        if not state.attacking or state.chargeSkill then self:End() end
    end,
})

local MechaChargeSlash = Ability.Define({
    name = "MechaChargeSlash",
    tags = { "Ability.Mecha.ChargeSlash" },
    activationBlocked = { "State.Dead" },
    activationOwnedTags = { "State.Attacking" },
    cancelAbilitiesWithTags = { "Ability.Mecha.Melee" },
    OnActivate = function(self) self.data.stage = 0 end,
    OnTick = function(self)
        if not state.charging and not state.chargeSkill then self:End() return end
        if (state.chargeStage or 0) > self.data.stage then
            self.data.stage = state.chargeStage
            self.asc:Log("charge stage " .. tostring(self.data.stage))
        end
    end,
})

local MechaQuickBoost = Ability.Define({
    name = "MechaQuickBoost",
    tags = { "Ability.Mecha.QuickBoost" },
    activationBlocked = { "State.Dead" },
    OnActivate = function(self)
        self:AddOwnedTag("State.Invulnerable")
        self:Delay(CONFIG.dodgeTime, function(instance) instance:RemoveOwnedTag("State.Invulnerable") end)
    end,
    OnTick = function(self)
        if not state.quickBoosting and self.elapsed >= CONFIG.dodgeTime then self:End() end
    end,
})

local MechaAssault = Ability.Define({
    name = "MechaAssault",
    tags = { "Ability.Mecha.Assault" },
    activationBlocked = { "State.Dead" },
    OnActivate = function(self) self.data.hit = {} end,
    OnTick = function(self)
        if not state.assaulting then self:End() return end
        for _, enemy in ipairs(EnemiesNear(obj.Location, CONFIG.ramRadius, CONFIG.ramHeight)) do
            if not self.data.hit[enemy.UUID] then
                self.data.hit[enemy.UUID] = true
                local direction = Horizontal(enemy.Location - obj.Location):Normalize()
                if Combat.ApplyDamage(obj, enemy, CONFIG.ramDamage, direction, enemy.Location) then
                    pcall(function() obj:PlayMechaHitImpact(enemy.Location + FVector(0, 0, 1.0), 2) end)
                    self:ApplyEffectToTarget(enemy, Combat.StunEffect, { setByCaller = { Duration = CONFIG.ramStun } })
                    if CONFIG.assaultShake > 0.0 then pcall(function() StartCameraShake(CONFIG.assaultShake) end) end
                end
            end
        end
    end,
})

local MechaBarrier = Ability.Define({
    name = "MechaBarrier",
    tags = { "Ability.Mecha.Barrier" },
    activationBlocked = { "State.Dead" },
    CanActivate = function()
        local _, _, _, cooldown = ReadDefense()
        return cooldown == nil or cooldown <= 0
    end,
    OnActivate = function(self)
        local ok, deployed = pcall(function() return obj:TryDeployMechaBarrier() end)
        if not ok or not deployed then self:Cancel() return end
        self:AddOwnedTag("State.Barrier")
    end,
    OnTick = function(self)
        local _, _, _, _, barrierHealth, remaining = ReadDefense()
        if self.elapsed > 0.2 and ((barrierHealth or 0) <= 0 or (remaining or 0) <= 0) then self:End() end
    end,
})

local MechaLanding = Ability.Define({
    name = "MechaLanding",
    tags = { "Ability.Mecha.Landing" },
    triggerEvents = { "Event.Mecha.Landed" },
    activationBlocked = { "State.Dead" },
    OnActivate = function(self, payload)
        payload = type(payload) == "table" and payload or {}
        local radius = payload.radius or CONFIG.landingRadius
        local damage = payload.damage or CONFIG.landingDamage
        local center = obj.Location
        local count = 0
        local victims = {}
        -- 충격파: 반경 안 적을 전부 바깥(사방)으로 날려 보내고, 공중에 뜬 뒤 피해를 준다
        for i, enemy in ipairs(EnemiesNear(center, radius, 4.0)) do
            local offset = Horizontal(enemy.Location - center)
            local distance = offset:Length()
            local away = distance > 0.2 and offset * (1.0 / distance)
                or FVector(math.cos(i * 2.4), math.sin(i * 2.4), 0.0) -- 바로 밑에 있던 적은 아무 쪽으로나
            local edge = math.min(1.0, distance / radius)
            self:ApplyEffectToTarget(enemy, Combat.StunEffect, { setByCaller = { Duration = CONFIG.landingStun } })
            local strength = CONFIG.landingLaunchNear + (CONFIG.landingLaunchFar - CONFIG.landingLaunchNear) * edge
            local up = CONFIG.landingLaunchUp * (0.85 + 0.3 * math.random())
            pcall(function() enemy:Launch((away + FVector(0, 0, up)):Normalize(), strength) end)
            victims[#victims + 1] = { enemy = enemy, falloff = 1.0 - 0.6 * edge, away = away }
            count = count + 1
        end
        self:Delay(CONFIG.landingDamageDelay, function()
            local kills = 0
            for _, v in ipairs(victims) do
                if v.enemy:IsValid() and Combat.IsAlive(v.enemy) then
                    Combat.ApplyDamage(obj, v.enemy, damage * v.falloff, v.away, v.enemy.Location)
                    if not Combat.IsAlive(v.enemy) then kills = kills + 1 end
                end
            end
            -- 웨이브 진행(DropZoneWaveGates)이 읽는다: 강하 처치는 제외하고, 착지 피해 처리와 메카 탑승이 끝난 뒤 새 적을 내보낸다.
            pcall(function()
                SetGameValue("MechaLandingKills", GetGameValue("MechaLandingKills", 0) + kills)
                SetGameValue("MechaLandingCount", GetGameValue("MechaLandingCount", 0) + 1)
            end)
            self:End()
        end)
        print(string.format("[MechaGAS] landing impact r=%.1f launched %d", radius, count))
    end,
})

-- ---------- 스킬 (1·2·3번 키) ----------

local function SkillFx(paths, location, direction, scaleValue, life)
    for _, path in ipairs(paths or {}) do
        pcall(function()
            local rotation = FRotator()
            if direction then rotation = FRotator(0.0, math.deg((math.atan2 or math.atan)(direction.y, direction.x)), 0.0) end
            SpawnParticle(path, location, rotation, { lifetime = life or 2.5, scale = scaleValue or 1.0 })
        end)
    end
end

local function SkillSound(path, volume)
    if path then pcall(function() PlaySoundAtLocation(path, obj.Location, volume or 1.0, 0.95 + 0.1 * math.random()) end) end
end

-- 적 하나에 스킬 피해 + 경직 + 날려 보내기 (보스는 날리지 않는다). 맞았으면 true
local function SkillHit(self, enemy, raw, away, stunSeconds, launch, up)
    if not Combat.ApplyDamage(obj, enemy, raw, away, enemy.Location) then return false end
    pcall(function() obj:PlayMechaHitImpact(enemy.Location + FVector(0, 0, 1.0), 2) end)
    if (stunSeconds or 0) > 0 then
        self:ApplyEffectToTarget(enemy, Combat.StunEffect, { setByCaller = { Duration = stunSeconds } })
    end
    if (launch or 0) > 0 and not enemy:HasTag("Boss") and Combat.IsAlive(enemy) then
        pcall(function() enemy:Launch((away + FVector(0, 0, up or 0.3)):Normalize(), launch) end)
    end
    return true
end

local function AwayFrom(center, enemy, index)
    local offset = Horizontal(enemy.Location - center)
    if offset:Length() > 0.2 then return offset:Normalize() end
    return FVector(math.cos(index * 2.4), math.sin(index * 2.4), 0.0)
end

local function SkillShake(amount, hitStopSeconds)
    if not isPlayer then return end
    if (amount or 0) > 0 then pcall(function() StartCameraShake(amount) end) end
    if (hitStopSeconds or 0) > 0 then pcall(function() StartHitStop(hitStopSeconds, 0.05) end) end
end

local function SkillCanStart()
    if not isPlayer or GetGameValue("CinematicActive", 0) > 0 then return false end
    if state.attacking or state.charging or state.chargeSkill or state.assaulting or state.quickBoosting then return false end
    local ok, ground = pcall(function() return obj:IsOnGround() end)
    if ok and ground == false then return false end
    local okPose, posing = pcall(function() return obj:IsMechaSkillPosing() end)
    return not (okPose and posing)
end

-- 공통 틀: 카메라 쪽으로 돌아서 C++ 동작을 틀고, duration 뒤 끝낸다. Run(self, facing)이 시각별 피해를 건다
local function DefineSkill(index, Run)
    local cfg = CONFIG.skills[index]
    return Ability.Define({
        name = cfg.name,
        tags = { "Ability.Mecha.Skill" .. index },
        activationBlocked = { "State.Dead", "State.Stunned" },
        activationOwnedTags = { "State.Attacking", "State.SuperArmor" },
        cancelOnTags = { "State.Dead" },
        -- 퀵모드(개발자 Shift+0)에서는 재사용 대기시간이 없다
        cooldown = function() return GetGameValue("DropZoneQuickMode", 0) >= 1 and 0 or cfg.cooldown end,
        CanActivate = function() return SkillCanStart() end,
        OnActivate = function(self, yaw)
            yaw = tonumber(yaw) or obj.Rotation.yaw
            pcall(function() obj.Rotation = FRotator(0.0, yaw, 0.0) end)
            local facing = FVector(math.cos(math.rad(yaw)), math.sin(math.rad(yaw)), 0.0)
            local ok, played = pcall(function() return obj:PlayMechaSkillPose(index, cfg.duration) end)
            if not ok or not played then self:Cancel() return end
            print(string.format("[MechaGAS] skill %d %s", index, cfg.name))
            Radio.Say("skill" .. index) -- 처음 쓸 때 한 번 (한 레벨에 한 번)
            Run(self, facing, cfg)
            self:Delay(cfg.duration, function(instance) instance:End() end)
        end,
        OnEnd = function(self, cancelled)
            if cancelled then pcall(function() obj:StopMechaSkillPose() end) end
        end,
    })
end

-- 1: 회전 베기
local MechaSkillWhirl = DefineSkill(1, function(self, facing, cfg)
    SkillSound(cfg.sound, 0.9)
    for _, at in ipairs(cfg.hits) do
        self:Delay(at, function()
            local center = obj.Location
            SkillFx(cfg.fx, center + FVector(0, 0, 0.6), facing, cfg.fxScale, 1.5)
            SkillSound(cfg.sound, 0.8)
            local hit = 0
            for i, enemy in ipairs(EnemiesNear(center, cfg.radius, 4.0)) do
                if SkillHit(self, enemy, cfg.damage, AwayFrom(center, enemy, i), cfg.stun, cfg.launch, cfg.up) then hit = hit + 1 end
            end
            SkillShake(hit > 0 and cfg.shake or cfg.shake * 0.4)
        end)
    end
end)

-- 2: 대지 강타
local MechaSkillSlam = DefineSkill(2, function(self, facing, cfg)
    SkillSound(cfg.windSound, 0.8)
    self:Delay(cfg.at, function()
        local center = obj.Location + facing * 2.0
        SkillFx(cfg.fx, center + FVector(0, 0, 0.2), facing, cfg.fxScale, 3.0)
        SkillSound(cfg.sound, 1.0)
        SkillShake(cfg.shake, cfg.hitStop)
        for i, enemy in ipairs(EnemiesNear(center, cfg.radius, 5.0)) do
            local distance = Horizontal(enemy.Location - center):Length()
            local falloff = 1.0 - (1.0 - cfg.edge) * math.min(1.0, distance / cfg.radius)
            SkillHit(self, enemy, cfg.damage * falloff, AwayFrom(center, enemy, i), cfg.stun, cfg.launch * falloff, cfg.up)
        end
    end)
end)

-- 3: 검풍 난무
local MechaSkillTempest = DefineSkill(3, function(self, facing, cfg)
    for n, h in ipairs(cfg.hits) do
        local final = n == #cfg.hits
        local cosHalf = math.cos(math.rad(math.min(h.angle, 359.0) * 0.5))
        self:Delay(h.at, function()
            local center = obj.Location
            local range = h.range
            if h.chop then
                SkillFx(cfg.chopFx, center + facing * (range * 0.55), facing, cfg.chopFxScale, 1.0)
                SkillSound(cfg.chopSound, 0.8)
            elseif final then
                SkillFx(cfg.finalFx, center + FVector(0, 0, 0.6), facing, cfg.finalFxScale, 1.0)
            end
            SkillSound(cfg.sound, final and 1.0 or 0.75)
            local hit = 0
            for i, enemy in ipairs(EnemiesNear(center, range, 4.0)) do
                local offset = Horizontal(enemy.Location - center)
                local distance = offset:Length()
                if distance < 1.5 or offset:Normalize():Dot(facing) >= cosHalf then
                    local away = AwayFrom(center, enemy, i)
                    if SkillHit(self, enemy, final and cfg.finalDamage or cfg.damage, away, cfg.stun,
                        final and cfg.finalLaunch or cfg.launch, cfg.up) then hit = hit + 1 end
                end
            end
            SkillShake(hit > 0 and (final and cfg.shake * 2.0 or cfg.shake) or 0, final and hit > 0 and 0.05 or 0)
        end)
    end
end)

local SKILL_TAGS = { "Ability.Mecha.Skill1", "Ability.Mecha.Skill2", "Ability.Mecha.Skill3" }

local ABILITIES = { MechaMelee, MechaChargeSlash, MechaQuickBoost, MechaAssault, MechaBarrier, MechaLanding,
    MechaSkillWhirl, MechaSkillSlam, MechaSkillTempest }

-- C++ 상태에 맞춰 어빌리티를 켠다 (끄는 것은 각 어빌리티의 OnTick이 한다)
local function Mirror(tag, on)
    if on and not asc:IsAbilityActive(tag) then asc:TryActivate(tag) end
end

local function ReadCombat()
    local ok, attacking, combo, chargeSkill, blade, quick, assault = pcall(function()
        return obj:GetMechaGASState()
    end)
    if ok then
        state.attacking, state.combo, state.chargeSkill = attacking, combo, chargeSkill
        state.bladeActive, state.quickBoosting, state.assaulting = blade, quick, assault
    end
    local okCharge, charging, stage = pcall(function() return obj:GetMechaChargeState() end)
    if okCharge then state.charging, state.chargeStage = charging, stage end
end

-- ---------- 플레이어 ----------

local function UpdatePlayer()
    local pawn = GetPlayerPawn()
    local now = pawn ~= nil and pawn:IsValid() and pawn.UUID == obj.UUID
    if now == isPlayer then return end
    isPlayer = now
    if isPlayer then
        obj:AddTag("Player")
        Publish()
        print("[MechaGAS] " .. obj.Name .. " is now the player")
    else
        obj:RemoveTag("Player")
    end
end

-- ---------- 파괴 연출 ----------

local function BonePosition(bone)
    local ok, position = pcall(function()
        return obj:GetSocketWorldPosition("SkeletalMeshComponent", bone, FVector(0, 0, 0))
    end)
    return ok and position or (obj.Location + FVector(0, 0, 1.0))
end

local function Sound(location, volume, pitch)
    pcall(function() PlaySoundAtLocation(CONFIG.deathSound, location, volume, pitch) end)
end

local function Shake(scale)
    if isPlayer and scale > 0.0 then pcall(function() StartCameraShake(scale) end) end
end

-- 조종석 카메라는 벽을 등지면 몸 안에 있어 폭발이 화면을 덮는다: 잔해 둘레에서 가장 트인 쪽으로 물러난 카메라로 바꾼다
local deathCamDir, deathCamPos   -- 죽을 때 고른 물러날 방향(단위), 현재 카메라 위치

local function LookRotation(from, to)
    local look = to - from
    local horizontal = math.sqrt(look.x * look.x + look.y * look.y)
    -- 이 엔진의 FRotator 피치는 + 가 아래를 본다
    return FRotator(math.deg(math.atan(-look.z, horizontal)), math.deg(math.atan(look.y, look.x)), 0)
end

-- 잔해(center)에서 direction 쪽으로 카메라가 설 수 있는 거리. 벽·천장(Visibility 레이)에 더해,
-- 레이에 안 걸리는 큰 적(보스 골렘 캡슐)도 원기둥으로 보고 피한다. 안 피하면 카메라가 골렘 몸속에 들어간다.
local function DeathCamFree(center, direction)
    local free = CONFIG.deathCamDistance
    local hit = Raycast(center, direction)
    if hit then free = math.min(free, (hit - center):Length() - 0.8) end
    local flat = Horizontal(direction)
    local flatLength = flat:Length()
    if flatLength < 0.01 then return free end
    flat = flat * (1.0 / flatLength)
    for _, enemy in ipairs(FindActorsInRadius(center, CONFIG.deathCamDistance + 10.0, "Enemy")) do
        local ok, radius = pcall(function() return enemy:GetCapsuleRadius() end)
        radius = (ok and radius or 1.0) + 0.8
        local to = Horizontal(enemy.Location - center)
        local along = to:Dot(flat)
        if along > 0.0 then
            local side = (to - flat * along):Length()
            if side < radius then
                local entry = along - math.sqrt(radius * radius - side * side)
                free = math.min(free, entry / flatLength)
            end
        end
    end
    return free
end

local function StartDeathCamera()
    if not isPlayer then return end
    local center = BonePosition("BD_Spine2")
    local yaw0 = math.rad(obj.Rotation.yaw) + math.pi -- 뒤쪽(원래 카메라 쪽)부터 본다
    local best, bestFree, bestScore = nil, 0.0, -1e9
    for i = 0, 11 do
        local yaw = yaw0 + i * math.pi / 6.0
        local direction = FVector(math.cos(yaw), math.sin(yaw), CONFIG.deathCamHeight):Normalize()
        local free = DeathCamFree(center, direction)
        -- 뒤쪽을 조금 더 좋아한다 (같은 거리면 원래 시점과 비슷하게)
        local score = free - math.min(i, 12 - i) * 0.05
        if score > bestScore then best, bestFree, bestScore = direction, free, score end
    end
    if not best or bestFree < 1.2 then return end
    deathCamDir = best
    deathCamPos = center + best * bestFree
    pcall(function()
        deathCam = SpawnActor("ACameraActor", deathCamPos, LookRotation(deathCamPos, center), {})
        if deathCam then SetViewTargetWithBlend(deathCam, CONFIG.deathCamBlend) end
    end)
end

-- 잔해를 따라간다. 메카는 죽는 순간 대공 잡기에 내리꽂히거나 넉백으로 날아가는 일이 많아서,
-- 죽은 자리에 고정해 두면 카메라가 빈 곳을 바라본다.
local function UpdateDeathCamera(dt)
    if not deathCam or not deathCamDir then return end
    if not deathCam:IsValid() then deathCam = nil; return end
    local center = BonePosition("BD_Spine2")
    local want = center + deathCamDir * math.max(1.2, DeathCamFree(center, deathCamDir))
    deathCamPos = deathCamPos + (want - deathCamPos) * (1.0 - math.exp(-dt / CONFIG.deathCamFollow))
    pcall(function()
        deathCam.Location = deathCamPos
        deathCam.Rotation = LookRotation(deathCamPos, center)
    end)
end

local function StopDeathCamera()
    if deathCam and deathCam:IsValid() then
        if isPlayer then pcall(function() SetViewTargetWithBlend(obj, 0) end) end
        deathCam:Destroy()
    end
    deathCam = nil
    deathCamDir, deathCamPos = nil, nil
end

local function UpdateDeath(dt)
    if not death then return end
    death.time = death.time + dt
    local pops = CONFIG.deathPops
    while death.pop <= #pops and death.time >= pops[death.pop].time do
        local position = BonePosition(pops[death.pop].bone)
        for _, path in ipairs(CONFIG.deathPopFx) do EnemyCore.SpawnFx(path, position, nil, 1.5) end
        Sound(position, 0.6, 1.3 + 0.15 * math.random())
        Shake(CONFIG.deathPopShake)
        death.pop = death.pop + 1
    end
    if not death.blasted and death.time >= CONFIG.deathBlastAt then
        death.blasted = true
        local center = BonePosition("BD_Spine2")
        local ground = EnemyCore.GroundAt(obj.Location)
        for i, path in ipairs(CONFIG.deathBlastFx) do
            EnemyCore.SpawnFx(path, center, nil, 3.0)
            -- 몸통 둘레로 몇 개 더 (한 점에서만 터지면 작아 보인다)
            local angle = i * 2.1
            EnemyCore.SpawnFx(path, center + FVector(math.cos(angle), math.sin(angle), 0.4) * 1.2, nil, 3.0)
        end
        EnemyCore.SpawnFx(CONFIG.deathBlastRingFx, ground + FVector(0, 0, 0.3), nil, 2.0)
        EnemyCore.SpawnGroundDecal(ground, CONFIG.deathScorchRadius, 6.0, { 0.05, 0.03, 0.02, 0.85 },
            EnemyCore.ORB_TEXTURE, { 0.0, 0.05, 4.5, 1.4 })
        EnemyCore.SpawnGroundDecal(ground, CONFIG.deathScorchRadius * 1.6, 1.0, { 1.0, 0.55, 0.15, 0.9 },
            EnemyCore.RING_TEXTURE, { 0.0, 0.03, 0.25, 0.7 })
        Sound(center, 1.0, 0.55)
        Sound(center, 1.0, 0.75)
        Shake(CONFIG.deathBlastShake)
        if isPlayer then pcall(function() StartHitStop(CONFIG.deathBlastHitStop, 0.05) end) end
        death.smoke = death.time
    end
    if death.blasted and death.time < CONFIG.deathSmokeUntil and death.time >= death.smoke then
        death.smoke = death.time + CONFIG.deathSmokeInterval * (0.7 + 0.6 * math.random())
        local bones = { "BD_Spine2", "HD_Neck", "AL_LeftArm", "AR_RightArm", "LG_LeftUpLeg", "LG_RightUpLeg" }
        EnemyCore.SpawnFx(CONFIG.deathSmokeFx, BonePosition(bones[math.random(#bones)]), nil, 1.2)
    end
    if death.time >= CONFIG.deathSmokeUntil and death.blasted then death = nil end
end

-- ---------- 기절 ----------

local function SendStun(seconds)
    pcall(function() obj:SetMechaStunned(seconds) end)
end

local function StartStun()
    if stun or not asc or asc:HasTag("State.Dead") then return end
    local remaining = asc:GetTimeRemaining("State.Stunned")
    stun = { sent = remaining, spark = 0.12 }
    SendStun(remaining)
    local head = BonePosition("HD_Neck")
    for _, path in ipairs(CONFIG.stunStartFx) do EnemyCore.SpawnFx(path, head, nil, 1.5) end
    Sound(head, 0.7, 1.6)
    Shake(CONFIG.stunShake)
    if isPlayer then pcall(function() StartHitStop(CONFIG.stunHitStop, 0.05) end) end
    print(string.format("[MechaGAS] stunned %.2fs", remaining))
end

local function EndStun(guard)
    if not stun then return end
    stun = nil
    SendStun(0)
    if guard and asc and not asc:HasTag("State.Dead") then
        asc:ApplyEffectToSelf(StunGuardEffect, { setByCaller = { Duration = CONFIG.stunGuard } })
    end
end

local function UpdateStun(dt)
    if not stun then return end
    -- 기절 중 또 맞아 길어졌으면 C++에도 늘린다 (애니메이션이 다시 움찔한다)
    local remaining = asc:GetTimeRemaining("State.Stunned")
    if remaining > stun.sent + 0.05 then SendStun(remaining) end
    stun.sent = remaining
    stun.spark = stun.spark - dt
    if stun.spark <= 0.0 then
        stun.spark = CONFIG.stunSparkInterval * (0.6 + 0.8 * math.random())
        local bones = CONFIG.stunSparkBones
        EnemyCore.SpawnFx(CONFIG.stunSparkFx, BonePosition(bones[math.random(#bones)]), nil, 1.0)
    end
end

local function Die(spec)
    EndStun(false)
    death = { time = 0.0, pop = 1, blasted = false, smoke = 0.0 }
    StartDeathCamera()
    asc:CancelAllAbilities()
    print("[MechaGAS] " .. obj.Name .. " destroyed")
    Publish()
    if isPlayer then
        for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
            actor:SendMessage("OnPlayerDead", obj, spec and spec.instigator)
        end
    end
end

-- 강공격에 맞으면 때린 쪽 반대로 밀려난다 (피격 애니메이션의 크게 휘청이는 변형과 같이 보인다)
local function Knockback(amount, spec)
    -- E travel has ordinary knockback resistance; damage and explicit boss stuns still apply.
    if obj.GetMechaDashState then local phase = obj:GetMechaDashState(); if phase == 2 then return end end
    local away
    local instigator = spec and spec.instigator
    if instigator and instigator:IsValid() then
        away = Horizontal(obj.Location - instigator.Location)
    elseif spec and spec.context and spec.context.direction then
        away = Horizontal(spec.context.direction)
    end
    if not away or away:Length() < 0.01 then return end
    local power = math.min(CONFIG.knockbackMax, CONFIG.knockbackPower + amount * CONFIG.knockbackPerDamage)
    pcall(function() obj:Launch((away:Normalize() + FVector(0, 0, 0.2)):Normalize(), power) end)
end

local function Reset()
    obj:SetMechaEmpDisabled(false)
    death = nil
    if stun then EndStun(false) end
    SendStun(0)
    StopDeathCamera()
    isPlayer = false
    lastSpec = nil
    state = {}
    asc = AbilitySystem.New(obj, {
        name = "Mecha",
        attributeSet = MechaSet,
        values = { MaxHealth = CONFIG.maxHealth, Health = CONFIG.maxHealth, AttackPower = CONFIG.attackPower },
        abilities = ABILITIES,
    })
    asc.isMecha = true              -- GE_Damage가 맞는 쪽의 mechaDamageTaken 배율을 곱한다 (잡몹은 크게, 보스는 1)
    asc.mechaStaggerable = true     -- Core.StunMecha(보스 강공격)가 이 ASC에만 기절을 건다
    asc:On("TagAdded", function(tag)
        if tag == "State.Stunned" then StartStun() end
        if tag == "State.MechaEmpDisabled" then obj:SetMechaEmpDisabled(true) end
    end)
    asc:On("TagRemoved", function(tag)
        if tag == "State.Stunned" then EndStun(true) end
        if tag == "State.MechaEmpDisabled" then obj:SetMechaEmpDisabled(false) end
    end)
    asc:On("AttributeChanged", function(name)
        if name == "Health" or name == "MaxHealth" then Publish() end
    end)
    asc:On("Damaged", function(amount, spec)
        print(string.format("[MechaGAS] took %.2f from %s, hp %.1f/%d", amount,
            spec and spec.instigator and spec.instigator:IsValid() and spec.instigator.Name or "?",
            asc:Get("Health"), CONFIG.maxHealth))
        asc:ApplyEffectToSelf(Combat.InvulnerableEffect, { setByCaller = { Duration = CONFIG.invulnerableTime } })
        if amount >= CONFIG.knockbackFrom and not asc:HasTag("State.Dead") then Knockback(amount, spec) end
    end)
    asc:On("Died", Die)
    asc:RegisterCue("Cue.Hit", function()
        if not isPlayer then return end
        if CONFIG.hitShake > 0.0 then pcall(function() StartCameraShake(CONFIG.hitShake) end) end
        pcall(function() StartHitStop(CONFIG.hitStop, 0.05) end)
    end)
    Sync()
    UpdatePlayer()
end

-- GetAbilitySystem / OnDamage / IsDead / Heal 메시지 (Combat.ApplyDamage·AbilitySystem.Find가 이걸로 찾는다)
Combat.InstallMessages(function() return asc end)

-- MechaController.lua의 배리어 키가 보낸다. ASC가 없으면 nil → 컨트롤러가 C++로 바로 편다
-- MechaController.lua가 1·2·3번 키를 누르면 부른다: obj:SendMessage("ActivateMechaSkill", 번호, 카메라 yaw)
function ActivateMechaSkill(index, yaw)
    local tag = SKILL_TAGS[tonumber(index) or 0]
    if not asc or not tag then return false end
    return asc:TryActivate(tag, yaw) ~= nil
end

function ActivateMechaBarrier()
    if not asc then return nil end
    return asc:TryActivate("Ability.Mecha.Barrier") and true or false
end

-- 다른 스크립트가 착지 충격파를 부를 때: mecha:SendMessage("MechaLanded", radius, damage)
function MechaLanded(radius, damage)
    if not asc then return nil end
    asc:SendEvent("Event.Mecha.Landed", { radius = radius, damage = damage })
    return true
end

function BeginPlay()
    Reset()
end

function OnReload()
    Reset()
end

-- 1·2·3번 스킬 쿨다운·사용 가능 여부를 C++ HUD(UMechaHUDWidget)에 넘긴다
local function UpdateSkillHUD()
    if not isPlayer or not asc then return end
    local canStart = SkillCanStart() and not asc:HasTag("State.Dead") and not asc:HasTag("State.Stunned")
    for i, tag in ipairs(SKILL_TAGS) do
        local cooldown = asc:GetCooldownRemaining(tag) or 0
        pcall(function() obj:SetMechaSkillHUD(i, cooldown, CONFIG.skills[i].cooldown, canStart and cooldown <= 0) end)
    end
end

function Tick(dt)
    UpdateDeath(dt)
    UpdateDeathCamera(dt)
    if not asc then return end
    UpdatePlayer()

    Sync()
    if not asc:HasTag("State.Dead") then
        ReadCombat()
        Mirror("Ability.Mecha.ChargeSlash", state.charging or state.chargeSkill)
        Mirror("Ability.Mecha.Melee", state.attacking and not state.chargeSkill)
        Mirror("Ability.Mecha.QuickBoost", state.quickBoosting)
        Mirror("Ability.Mecha.Assault", state.assaulting)
        UpdateStun(dt)
    end
    asc:Tick(dt)
    UpdateSkillHUD()
end

function EndPlay()
    obj:SetMechaEmpDisabled(false)
    stun = nil
    if isPlayer then obj:RemoveTag("Player") end
end
