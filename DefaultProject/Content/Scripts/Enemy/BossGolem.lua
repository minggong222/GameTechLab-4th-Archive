-- 보스 골렘 (DropZoneBoss의 FoundryGolem). BossRobot.lua와 같은 흐름(등장 → 1페이즈 → 체력 50%에서 전환 → 2페이즈)이지만
-- 패턴은 애니메이션 몽타주로 돈다:
--   약공격  콤보      GolemComboLight  (Attack3 정타·역타 → Attack2 훅으로 이은 3타, 판정 0.30 / 0.93 / 1.57초)
--   강공격  점프 내려찍기 GolemHammerSlam (플레이어 쪽으로 뛰어올라 착지하며 바닥을 찍는다, 판정 1.02초, 2페이즈는 충격파)
--   강공격  도약 강타 GolemLeapSmash   (Attack4, 루트 모션으로 약 3m 뛰어들어 찍는다, 판정 1.40초)
-- 몽타주는 애님 블루프린트(Animations/BossGolem.animblueprint)의 FullBody 슬롯에서 재생된다.
-- 등장·페이즈 전환 포효와 경직·사망은 블루프린트 상태 머신(IsRaging / IsHit / IsDead)을 그대로 쓴다.
--
-- 패턴 고르기 (단조롭지 않게):
--   - 거리별 가중치 랜덤. 가까우면 콤보·내려찍기, 중거리면 내려찍기·도약, 멀면 도약 또는 걸어서 접근
--   - 약공격을 연달아 쓸수록 강공격 확률이 오르고, 약공격 3번 뒤에는 강공격만, 강공격 2번 뒤에는 약공격 쪽으로
--   - 같은 패턴은 확률이 절반, 강공격은 각자 쿨다운이 있다
--   - 패턴 사이 간격은 매번 랜덤. 가끔 옆걸음으로 돌며 간을 보다가(가까이 붙으면 바로 콤보) 들어온다
--   - 콤보 끝에 일정 확률로 내려찍기로 이어 친다 (2페이즈에서 더 자주)
--   - 2페이즈: 몽타주가 빨라지고(AnimRate), 간격이 짧아지고, 강공격 비중이 오른다
-- 경직: 콤보와 내려찍기 준비 동작 중에는 경직으로 끊긴다. 망치를 내리치는 순간과 도약 강타 전체는 State.SuperArmor.
-- 기절(그로기): 받은 피해가 기절 게이지(groggyMax)를 채우면 털썩 주저앉아 groggyRecoverAt초 동안 무방비가 된다 (GolemGroggy).
--   강공격(Ability.Golem.Heavy) 중에 맞힌 피해는 groggyHeavyScale배로 쌓인다. 한동안 안 맞으면 게이지가 줄어든다.
--   슈퍼아머 중(점프·도약 공중)에 차면 그 동작이 끝난 뒤 쓰러진다. 일어난 뒤 groggyLockout초 동안은 게이지가 쌓이지 않는다.
--   기절 중 체력이 50% 아래로 내려가면 페이즈 전환은 일어난 뒤에 한다.
--   HUD: GetGameValue("BossGroggy") 게이지 0~1 (기절 중에는 남은 시간 비율), "BossStunned" 기절 중 1
--
-- 신호 (게임 흐름 담당과의 약속, BossRobot.lua와 같다):
--   GetGameValue("BossActive") 등장하면 1, 죽으면 0 / "BossHealth" 체력 비율 / "BossPhase" 1·2 / "BossDead" 죽으면 1
--   죽을 때 "GameFlow" 태그가 붙은 액터마다 SendMessage("OnBossDead", boss)
--
-- GAS 구성:
--   어트리뷰트  Combat.Set + AnimRate(몽타주 속도), CooldownScale(패턴 간격 배율)
--   어빌리티    GolemIntro / GolemPhaseShift (Ability.Boss.Intro / .PhaseShift, State.Invulnerable)
--               GolemComboLight  (Ability.Golem.Light.Combo)
--               GolemHammerSlam  (Ability.Golem.Heavy.Slam, 쿨다운 Cooldown.GolemHammerSlam)
--               GolemLeapSmash   (Ability.Golem.Heavy.Leap, 쿨다운 Cooldown.GolemLeapSmash)
--               GolemGroggy      (Ability.Boss.Groggy, State.Groggy + State.SuperArmor 동안 다른 패턴 금지)
--   이펙트      GE_GolemPhase2 (무한): Boss.Phase2, MoveSpeed ×1.2, AnimRate ×1.15, CooldownScale ×0.7
--               GE_GolemPatternCooldown: 패턴 사이 간격 (Cooldown.Boss.Pattern)

local Attributes = require("GAS/Attributes")
local Effect = require("GAS/Effect")
local Ability = require("GAS/Ability")
local Combat = require("GAS/Combat")
local Core = require("Enemy/EnemyCore")

local CONFIG = {
    maxHealth = 60,
    walkSpeed = 260.0,
    turnRate = 220.0,
    detectionRadius = 30.0,
    loseRadius = 80.0,
    ignoreAlerts = true,
    countKill = false,
    healthKey = "BossHealth",
    poise = 5,
    hitStun = 0.35,
    knockback = 0.0,            -- 거대한 몸이 밀려나면 어색하다
    deathLifeSpan = 12.0,
    ragdollOnDeath = false,     -- 래그돌 없이 애님 블루프린트 Death 상태(Death1)로 쓰러진다
    hitShake = 0.05,
    deathShake = 0.9,
    deathHitStop = 0.25,
    animLock = false,

    introTime = 1.6,
    phase2Ratio = 0.5,
    phaseShiftTime = 2.0,
    phaseShiftPushRadius = 6.0,
    phaseShiftPush = 9.0,
    phase2SpeedScale = 1.2,
    phase2AnimRate = 1.15,
    phase2CooldownScale = 0.7,

    -- 패턴 사이 간격 (초, 랜덤, CooldownScale 배)
    gapMin = 0.5,
    gapMax = 1.3,
    stalkChance = 0.3,          -- 패턴이 끝난 뒤 옆걸음으로 간을 볼 확률
    stalkMin = 0.8,
    stalkMax = 1.8,
    stalkSpeedScale = 0.45,
    stalkPunishRange = 2.6,     -- 간을 보는 중 이보다 가까이 오면 바로 콤보

    -- 약공격: 3타 콤보. 시간은 몽타주 기준(AnimRate로 나눈다), 판정은 앞쪽 부채꼴
    comboMontage = "Animations/GolemComboLight.animmontage",
    comboLength = 2.77,
    comboRange = 3.8,           -- 이 거리 안이면 고를 수 있다
    comboHits = {
        { time = 0.30, forward = 1.4, radius = 2.6, halfAngle = 80, damage = 1 },
        { time = 0.93, forward = 1.6, radius = 2.8, halfAngle = 80, damage = 1 },
        { time = 1.57, forward = 2.2, radius = 3.4, halfAngle = 70, damage = 2 },
    },
    comboTelegraphLead = 0.3,   -- 판정 이만큼 전에 바닥 예고
    comboTrackFrom = 1.0,       -- 마지막 훅 전에 대상 쪽으로 천천히 돈다
    comboTrackTo = 1.35,
    comboChainChance = 0.3,     -- 콤보 끝에 내려찍기로 이을 확률 (2페이즈는 comboChainChancePhase2)
    comboChainChancePhase2 = 0.55,
    comboChainAt = 2.35,
    comboRecover = 0.15,

    -- 강공격: 점프 내려찍기. 시작할 때 대상 위치로 착지 지점을 정하고(예고 원), 이륙~착지 동안 그만큼 앞으로 날아간다.
    -- 점프 높이는 클립에 있고 앞으로 가는 거리만 스크립트가 캡슐을 옮긴다 (make_golem_attacks.py의 SLAM_TAKEOFF/SLAM_LAND와 같은 값)
    slamMontage = "Animations/GolemHammerSlam.animmontage",
    slamLength = 2.73,
    slamMin = 1.2,
    slamMax = 9.0,
    slamImpact = 1.02,
    slamTakeoff = 0.50,
    slamLand = 1.00,
    slamMaxTravel = 6.5,        -- 점프로 이동하는 최대 거리 (m)
    slamArmorFrom = 0.45,       -- 이때부터 판정까지 경직 면역
    slamForward = 2.3,          -- 착지한 몸에서 망치 머리까지 (판정 원 중심)
    slamRight = 0.37,
    slamRadius = 3.0,
    slamDamage = 3,
    slamShake = 0.6,
    slamCooldown = 4.0,
    slamWaveBolts = 10,         -- 2페이즈 충격파
    slamWaveSpeed = 7.5,
    slamRecover = 0.2,

    -- 강공격: 도약 강타 (Attack4 루트 모션). 착지 판정 원은 시작 위치 기준 앞 forward m
    leapMontage = "Animations/GolemLeapSmash.animmontage",
    leapLength = 2.93,
    leapMin = 4.0,
    leapMax = 8.0,
    leapImpact = 1.40,
    leapForward = 4.3,
    leapRight = -0.28,
    leapRadius = 3.3,
    leapDamage = 3,
    leapShake = 0.8,
    leapCooldown = 6.0,
    leapRecover = 0.3,

    -- 기절 (그로기)
    groggyMontage = "Animations/GolemGroggy.animmontage",
    groggyLength = 6.0,         -- 몽타주 길이 (주저앉기 1.1초 + 비틀 3.5초 + 일어나기 1.4초)
    groggyRecoverAt = 4.6,      -- 이때 일어나기 시작한다 (HUD 기절 표시도 여기서 끝)
    groggyMax = 14,             -- 이만큼 피해가 쌓이면 기절
    groggyHeavyScale = 2.0,     -- 강공격 중에 맞힌 피해 배율 (빈틈을 노리면 빨리 찬다)
    groggyDecayDelay = 3.0,     -- 이 시간 동안 안 맞으면
    groggyDecayRate = 2.0,      -- 초당 이만큼 줄어든다
    groggyLockout = 8.0,        -- 일어난 뒤 게이지가 쌓이지 않는 시간
    groggyShake = 0.5,

    impactSound = "Sounds/Weapons_Rifle_Noise-Exterior-Close_01.WAV",
    swingSound = nil,
    impactFx = nil,
    roarFx = nil,
}

-- ---------- GAS 정의 ----------

local GolemSet = Attributes.Extend(Combat.Set, {
    AnimRate = { default = 1, min = 0.1 },
    CooldownScale = { default = 1, min = 0 },
})
CONFIG.attributeSet = GolemSet

local cfg
local asc
local started
local brain         -- 패턴 기록과 간보기 상태

local PATTERN_BLOCKED = { "State.Dead", "State.Stunned", "State.Recovering", "Cooldown.Boss.Pattern" }

local Phase2Effect = Effect.Infinite({
    name = "GE_GolemPhase2",
    grantedTags = { "Boss.Phase2" },
    modifiers = {
        { attribute = "MoveSpeed", op = "Multiply", magnitude = function() return cfg.phase2SpeedScale end },
        { attribute = "AnimRate", op = "Multiply", magnitude = function() return cfg.phase2AnimRate end },
        { attribute = "CooldownScale", op = "Multiply", magnitude = function() return cfg.phase2CooldownScale end },
    },
})

local PatternCooldown = Effect.Duration({
    name = "GE_GolemPatternCooldown",
    duration = { setByCaller = "Duration", default = 1.0 },
    grantedTags = { "Cooldown.Boss.Pattern" },
})

local function IsPhase2()
    return asc:HasTag("Boss.Phase2")
end

local function Rate()
    return asc:Get("AnimRate", 1)
end

-- 몽타주 기준 시간 → 실제 초
local function At(seconds)
    return seconds / Rate()
end

local function RandomRange(a, b)
    return a + (b - a) * math.random()
end

local function SetPatternCooldown(seconds)
    asc:RemoveEffectsByName(PatternCooldown.name)
    if seconds > 0.0 then
        asc:ApplyEffectToSelf(PatternCooldown, { setByCaller = { Duration = seconds } })
    end
end

-- 패턴이 끝난 뒤: seconds초 멈추고, 랜덤한 패턴 간격을 건다. 가끔은 간을 본다
local function Recover(seconds)
    local scale = asc:Get("CooldownScale", 1)
    SetPatternCooldown(RandomRange(cfg.gapMin, cfg.gapMax) * scale)
    Core.Recover(seconds)
    if math.random() < cfg.stalkChance then
        brain.stalkTime = RandomRange(cfg.stalkMin, cfg.stalkMax) * scale
        brain.stalkSide = math.random() < 0.5 and -1 or 1
    end
end

local function PlayMontage(path)
    Core.Stop()
    Core.PlayMontage(path, Rate())
end

local function StopMontage(blendOut)
    pcall(function()
        local graph = obj:GetAnimGraph()
        if graph then graph:StopMontage("FullBody", blendOut or 0.2) end
    end)
end

local function Forward()
    local yaw = math.rad(obj.Rotation.yaw)
    return FVector(math.cos(yaw), math.sin(yaw), 0.0)
end

local function Right()
    local yaw = math.rad(obj.Rotation.yaw)
    return FVector(-math.sin(yaw), math.cos(yaw), 0.0)
end

-- 몸 기준 (앞, 오른쪽) 오프셋의 바닥 위치
local function LocalPoint(forward, right)
    return obj.Location + Forward() * forward + Right() * right
end

local function Impact(center, radius, damage, shake)
    Core.DamageInRadius(center, radius, cfg.targetTag, damage, obj)
    Core.SpawnGroundDecal(center, radius, 0.45, Core.COLOR_DANGER, Core.RING_TEXTURE, { 0.0, 0.02, 0.1, 0.3 })
    Core.PlaySound(cfg.impactSound, center, 1.0, 0.5)
    Core.ActivateFx(cfg.impactFx)
    Core.Shake(shake)
    Core.HitStop(0.07)
end

-- 앞쪽 부채꼴(반지름 radius, 반각 halfAngle도) 안의 대상에게 피해. 부채꼴 원점은 몸 중심
local function SweepHit(hit)
    local forward = Forward()
    local cosine = math.cos(math.rad(hit.halfAngle))
    local center = obj.Location
    for _, actor in ipairs(Core.FindInCylinder(center, hit.forward + hit.radius * 0.5, cfg.targetTag)) do
        local offset = Core.Horizontal(actor.Location - center)
        local distance = offset:Length()
        local inside = distance < 1.0 or offset:Normalize():Dot(forward) >= cosine
        if inside and actor:IsValid() then
            if Combat.ApplyDamage(obj, actor, hit.damage, forward) then
                Core.Shake(0.15 * hit.damage)
            end
        end
    end
end

local function Roar(pushPlayers)
    Core.Stop()
    StopMontage(0.15)
    Core.Shake(0.6)
    Core.ActivateFx(cfg.roarFx)
    Core.Anim("IsRaging")
    for i = 1, 3 do
        Core.SpawnGroundDecal(obj.Location, cfg.phaseShiftPushRadius * i / 3, 0.9, Core.COLOR_WARN, Core.RING_TEXTURE,
            { 0.15 * (i - 1), 0.05, 0.3, 0.3 })
    end
    if pushPlayers then
        for _, actor in ipairs(FindActorsInRadius(obj.Location, cfg.phaseShiftPushRadius, cfg.targetTag)) do
            local away = Core.Horizontal(actor.Location - obj.Location):Normalize()
            pcall(function() actor:Launch((away + FVector(0, 0, 0.5)):Normalize(), cfg.phaseShiftPush) end)
        end
    end
end

-- ---------- 어빌리티: 등장·페이즈 전환 ----------

local Intro = Ability.Define({
    name = "GolemIntro",
    tags = { "Ability.Boss.Intro" },
    activationBlocked = { "State.Dead" },
    activationOwnedTags = { "State.Invulnerable" },
    cancelOnTags = { "State.Dead" },

    OnActivate = function(self)
        SetGameValue("BossActive", 1)
        SetGameValue("BossPhase", 1)
        Roar(false)
        self:Delay(cfg.introTime, function()
            Recover(0.3)
            brain.stalkTime = 0.0
            self:End()
        end)
    end,
})

local PhaseShift = Ability.Define({
    name = "GolemPhaseShift",
    tags = { "Ability.Boss.PhaseShift" },
    activationBlocked = { "State.Dead", "Boss.Phase2", "State.Groggy" },
    activationOwnedTags = { "State.Invulnerable" },
    cancelAbilitiesWithTags = { "Ability.Golem" },
    cancelOnTags = { "State.Dead" },

    OnActivate = function(self)
        asc:ApplyEffectToSelf(Phase2Effect)
        SetGameValue("BossPhase", 2)
        Core.ClearProjectiles()
        Roar(true)
        self:Delay(cfg.phaseShiftTime, function()
            Recover(0.3)
            brain.stalkTime = 0.0
            brain.lightStreak = 2 -- 전환 직후 첫 패턴은 강공격이 나오기 쉽게
            self:End()
        end)
    end,
})

-- ---------- 어빌리티: 약공격 3타 콤보 ----------

local Combo -- ComboLight 끝에서 내려찍기로 잇기 위해 앞에 선언

local function SlamAvailable(targetActor)
    if not targetActor or asc:HasTag("Cooldown.GolemHammerSlam") then return false end
    local distance = Core.DistanceTo(targetActor)
    return distance >= cfg.slamMin and distance <= cfg.slamMax
end

Combo = Ability.Define({
    name = "GolemComboLight",
    tags = { "Ability.Golem.Light.Combo" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        Core.FaceLocation(targetActor.Location, true)
        PlayMontage(cfg.comboMontage)

        for _, hit in ipairs(cfg.comboHits) do
            self:Delay(At(math.max(0.0, hit.time - cfg.comboTelegraphLead)), function()
                Core.ShowTelegraph(LocalPoint(hit.forward, 0.0), hit.radius * 0.75, At(cfg.comboTelegraphLead),
                    Core.COLOR_WARN)
            end)
            self:Delay(At(hit.time), function() SweepHit(hit) end)
        end

        local chainChance = IsPhase2() and cfg.comboChainChancePhase2 or cfg.comboChainChance
        self.data.chain = math.random() < chainChance
        self:Delay(At(cfg.comboChainAt), function()
            local t = self.data.target
            if self.data.chain and t and t:IsValid() and SlamAvailable(t) then
                self.data.chained = true
                self:End()
                if asc:TryActivate("Ability.Golem.Heavy.Slam", t) then brain.Record("slam") end
            end
        end)
        self:Delay(At(cfg.comboLength), function()
            Recover(cfg.comboRecover)
            self:End()
        end)
    end,

    OnTick = function(self)
        local t = self.data.target
        local time = self.elapsed * Rate()
        if t and t:IsValid() and time >= cfg.comboTrackFrom and time <= cfg.comboTrackTo then
            Core.FaceLocation(t.Location)
        end
    end,

    OnEnd = function(self, cancelled)
        if cancelled then
            StopMontage(0.15)
            if not Core.IsDead() and asc:HasTag("State.Stunned") then Recover(cfg.hitStun + 0.3) end
        end
    end,
})

-- ---------- 어빌리티: 강공격 망치 내려찍기 ----------

local Slam = Ability.Define({
    name = "GolemHammerSlam",
    tags = { "Ability.Golem.Heavy.Slam" },
    -- 콤보에서 이어 칠 때는 패턴 간격이 없으므로 Cooldown.Boss.Pattern만 막지 않아도 된다
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },
    cooldown = function() return cfg.slamCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        Core.FaceLocation(targetActor.Location, true)
        PlayMontage(cfg.slamMontage)
        -- 망치 머리가 지금 대상이 있는 곳에 떨어지도록 점프 거리를 정한다. 착지 지점은 여기서 고정 (예고 = 판정)
        local travel = math.max(0.0, math.min(Core.DistanceTo(targetActor) - cfg.slamForward, cfg.slamMaxTravel))
        self.data.direction = Forward()
        self.data.speed = travel / At(cfg.slamLand - cfg.slamTakeoff)
        local center = LocalPoint(cfg.slamForward + travel, cfg.slamRight)
        local impact = At(cfg.slamImpact)
        Core.ShowTelegraph(center, cfg.slamRadius, impact)

        self:Delay(At(cfg.slamArmorFrom), function() self:AddOwnedTag("State.SuperArmor") end)
        self:Delay(impact, function()
            self:RemoveOwnedTag("State.SuperArmor")
            self.data.struck = true
            Impact(center, cfg.slamRadius, cfg.slamDamage, cfg.slamShake)
            if IsPhase2() then
                for i = 1, cfg.slamWaveBolts do
                    local angle = 2.0 * math.pi * (i - 1) / cfg.slamWaveBolts
                    local direction = FVector(math.cos(angle), math.sin(angle), 0.0)
                    Core.FireGroundProjectile({
                        from = center + direction * cfg.slamRadius * 0.6,
                        direction = direction,
                        speed = cfg.slamWaveSpeed,
                        radius = 0.6,
                        damage = 1,
                        lifetime = 2.5,
                        color = Core.COLOR_DANGER,
                    })
                end
            end
        end)
        self:Delay(At(cfg.slamLand), function() Core.Stop() end)
        self:Delay(At(cfg.slamLength), function()
            Recover(cfg.slamRecover)
            self:End()
        end)
    end,

    -- 공중에 있는 동안 캡슐을 착지 지점 쪽으로 옮긴다 (벽·캐릭터는 이동 쓸기로 막힌다)
    OnTick = function(self)
        local time = self.elapsed * Rate()
        if self.data.speed > 0.0 and time >= cfg.slamTakeoff and time < cfg.slamLand then
            pcall(function() obj:OverrideGroundVelocity(self.data.direction * self.data.speed) end)
        end
    end,

    OnEnd = function(self, cancelled)
        if cancelled then
            StopMontage(0.15)
            Core.Stop()
            if not self.data.struck and not Core.IsDead() and asc:HasTag("State.Stunned") then
                Recover(cfg.hitStun + 0.4)
            end
        end
    end,
})

-- ---------- 어빌리티: 강공격 도약 강타 (루트 모션) ----------
-- 몽타주의 루트 모션이 캡슐을 앞으로 옮긴다. 도는 동안 이동·회전 입력을 주지 않는다.

local Leap = Ability.Define({
    name = "GolemLeapSmash",
    tags = { "Ability.Golem.Heavy.Leap" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking", "State.SuperArmor" },
    cancelOnTags = { "State.Dead" },
    cooldown = function() return cfg.leapCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        Core.FaceLocation(targetActor.Location, true)
        PlayMontage(cfg.leapMontage)
        local center = LocalPoint(cfg.leapForward, cfg.leapRight)
        local impact = At(cfg.leapImpact)
        Core.ShowTelegraph(center, cfg.leapRadius, impact)

        self:Delay(impact, function()
            Impact(center, cfg.leapRadius, cfg.leapDamage, cfg.leapShake)
        end)
        self:Delay(At(cfg.leapLength), function()
            Core.Stop()
            Recover(cfg.leapRecover)
            self:End()
        end)
    end,

    OnEnd = function(self, cancelled)
        if cancelled then StopMontage(0.2) end
    end,
})

-- ---------- 어빌리티: 기절 (그로기) ----------
-- 하던 패턴을 끊고 주저앉는다. 도는 동안 State.Groggy(다른 패턴·페이즈 전환 금지) + State.SuperArmor(경직이 몽타주를 끊지 않게).

local function SetGroggyValue(value)
    if brain.groggyShown ~= value then
        brain.groggyShown = value
        SetGameValue("BossGroggy", value)
    end
end

local Groggy = Ability.Define({
    name = "GolemGroggy",
    tags = { "Ability.Boss.Groggy" },
    activationBlocked = { "State.Dead", "State.Groggy" },
    activationOwnedTags = { "State.Groggy", "State.SuperArmor" },
    cancelAbilitiesWithTags = { "Ability.Golem" },
    cancelOnTags = { "State.Dead" },

    OnActivate = function(self)
        brain.groggy = 0.0
        brain.groggyPending = false
        brain.stalkTime = 0.0
        Core.Stop()
        StopMontage(0.1)
        Core.PlayMontage(cfg.groggyMontage, 1.0)
        Core.Shake(cfg.groggyShake)
        Core.SpawnGroundDecal(obj.Location, 3.5, 0.8, Core.COLOR_WARN, Core.RING_TEXTURE, { 0.0, 0.05, 0.25, 0.3 })
        SetGameValue("BossStunned", 1)
        self:Delay(cfg.groggyRecoverAt, function() SetGameValue("BossStunned", 0) end)
        self:Delay(cfg.groggyLength, function()
            brain.groggyLock = cfg.groggyLockout
            -- 일어나자마자 강공격이 나오지 않게 약공격 쪽에서 다시 시작한다
            brain.lightStreak, brain.heavyStreak, brain.last = 0, 1, nil
            Recover(0.2)
            self:End()
        end)
    end,

    OnTick = function(self)
        SetGroggyValue(math.max(0.0, 1.0 - self.elapsed / cfg.groggyRecoverAt))
    end,

    OnEnd = function(self, cancelled)
        SetGameValue("BossStunned", 0)
        SetGroggyValue(0.0)
        if cancelled then StopMontage(0.15) end
    end,
})

-- 받은 피해를 기절 게이지에 쌓는다 (Core.Setup onDamaged)
local function AddGroggy(amount)
    if asc:HasTag("State.Groggy") or brain.groggyLock > 0.0 or brain.groggyPending then return end
    local scale = asc:IsAbilityActive("Ability.Golem.Heavy") and cfg.groggyHeavyScale or 1.0
    brain.groggy = brain.groggy + amount * scale
    brain.groggyIdle = 0.0
    if brain.groggy >= cfg.groggyMax then
        brain.groggy = cfg.groggyMax
        brain.groggyPending = true -- 슈퍼아머(공중)가 끝나는 프레임에 Tick이 쓰러뜨린다
    end
end

-- 매 프레임: 게이지 감소·잠금 시간, 미뤄 둔 기절·페이즈 전환
local function UpdateGroggy(dt)
    if asc:HasTag("State.Groggy") then return end
    if brain.groggyLock > 0.0 then
        brain.groggyLock = brain.groggyLock - dt
    end
    if brain.groggyPending then
        if not asc:HasAnyTags({ "State.SuperArmor", "State.Invulnerable" }) then
            asc:TryActivate("Ability.Boss.Groggy")
            return
        end
    elseif brain.groggy > 0.0 then
        brain.groggyIdle = brain.groggyIdle + dt
        if brain.groggyIdle >= cfg.groggyDecayDelay then
            brain.groggy = math.max(0.0, brain.groggy - cfg.groggyDecayRate * dt)
        end
    end
    SetGroggyValue(brain.groggy / cfg.groggyMax)
    if not IsPhase2() and Core.GetHealthRatio() <= cfg.phase2Ratio then
        asc:TryActivate("Ability.Boss.PhaseShift")
    end
end

-- ---------- 패턴 선택 ----------

local PATTERNS = {
    combo = { tag = "Ability.Golem.Light.Combo", heavy = false },
    slam = { tag = "Ability.Golem.Heavy.Slam", heavy = true },
    leap = { tag = "Ability.Golem.Heavy.Leap", heavy = true },
}

local function Weights(distance)
    local weights = {}
    local phase2 = IsPhase2()
    local heavyBonus = phase2 and 0.35 or 0.0

    if distance <= cfg.comboRange then
        weights.combo = 1.0
    end
    if distance >= cfg.slamMin and distance <= cfg.slamMax and not asc:HasTag("Cooldown.GolemHammerSlam") then
        weights.slam = 0.5 + 0.3 * brain.lightStreak + heavyBonus
    end
    if distance >= cfg.leapMin and distance <= cfg.leapMax and not asc:HasTag("Cooldown.GolemLeapSmash") then
        -- 멀수록 도약을 고른다
        weights.leap = 0.6 + (distance - cfg.leapMin) * 0.25 + heavyBonus
    end

    -- 약공격 3번 뒤에는 강공격만, 강공격 2번 뒤에는 약공격 쪽으로
    if brain.lightStreak >= 3 and (weights.slam or weights.leap) then weights.combo = nil end
    if brain.heavyStreak >= 2 and weights.combo then
        weights.slam = nil
        weights.leap = nil
    end
    if brain.last and weights[brain.last] then
        weights[brain.last] = weights[brain.last] * 0.5
    end
    return weights
end

local function Record(name)
    brain.last = name
    if PATTERNS[name].heavy then
        brain.heavyStreak = brain.heavyStreak + 1
        brain.lightStreak = 0
    else
        brain.lightStreak = brain.lightStreak + 1
        brain.heavyStreak = 0
    end
end

local function ChoosePattern(targetActor)
    if asc:HasTag("Cooldown.Boss.Pattern") then return false end
    local weights = Weights(Core.DistanceTo(targetActor))
    local total = 0.0
    for _, w in pairs(weights) do total = total + w end
    if total <= 0.0 then return false end

    local roll = math.random() * total
    local order = { "combo", "slam", "leap" } -- pairs 순서가 매번 달라도 같은 roll이면 같은 결과
    for _, name in ipairs(order) do
        local w = weights[name]
        if w then
            roll = roll - w
            if roll <= 0.0 then
                if asc:TryActivate(PATTERNS[name].tag, targetActor) then
                    Record(name)
                    return true
                end
                return false
            end
        end
    end
    return false
end

-- 패턴 사이 간보기: 대상을 바라본 채 옆걸음. 가까이 붙으면 바로 콤보
local function Stalk(targetActor, dt)
    brain.stalkTime = brain.stalkTime - dt
    if Core.DistanceTo(targetActor) <= cfg.stalkPunishRange and not asc:HasTag("Cooldown.Boss.Pattern") then
        brain.stalkTime = 0.0
        if asc:TryActivate(PATTERNS.combo.tag, targetActor) then
            Record("combo")
            return
        end
    end
    Core.FaceLocation(targetActor.Location)
    local toTarget = Core.DirectionTo(targetActor.Location)
    local side = FVector(-toTarget.y, toTarget.x, 0.0) * brain.stalkSide
    if not Core.StrafeTo(side, dt, cfg.stalkSpeedScale) then
        brain.stalkSide = -brain.stalkSide
    end
end

-- ---------- 사망·리셋 ----------

local function OnBossDeath()
    StopMontage(0.1)
    SetGameValue("BossStunned", 0)
    SetGameValue("BossGroggy", 0)
    SetGameValue("BossActive", 0)
    SetGameValue("BossDead", 1)
    for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
        actor:SendMessage("OnBossDead", obj)
    end
end

local function Reset()
    cfg = Core.Setup(CONFIG, {
        onDamaged = function(amount)
            if Core.IsDead() then return end
            if started then AddGroggy(amount) end
            if not IsPhase2() and Core.GetHealthRatio() <= cfg.phase2Ratio then
                asc:TryActivate("Ability.Boss.PhaseShift") -- 기절 중이면 막히고, 일어난 뒤 UpdateGroggy가 다시 시도한다
            end
        end,
        onStagger = function() StopMontage(0.1) end,
        onDeath = OnBossDeath,
    })
    asc = Core.GetAbilitySystem()
    for _, def in ipairs({ Intro, PhaseShift, Combo, Slam, Leap, Groggy }) do
        asc:GiveAbility(def)
    end
    started = false
    brain = { last = nil, lightStreak = 0, heavyStreak = 0, stalkTime = 0.0, stalkSide = 1, Record = Record,
        groggy = 0.0, groggyIdle = 0.0, groggyLock = 0.0, groggyPending = false, groggyShown = nil }
    StopMontage(0.0)
    SetGroggyValue(0.0)
    SetGameValue("BossStunned", 0)
    SetGameValue("BossDead", 0)
    SetGameValue("BossActive", 0)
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
    if Core.IsDead() then return end

    if not started then
        if Core.UpdateTarget(dt) then
            started = true
            asc:TryActivate("Ability.Boss.Intro")
        end
        return
    end
    UpdateGroggy(dt)
    if Core.IsBusy() then return end

    local targetActor = Core.UpdateTarget(dt)
    if not targetActor then
        Core.Stop()
        return
    end
    if brain.stalkTime > 0.0 then
        Stalk(targetActor, dt)
        return
    end
    if ChoosePattern(targetActor) then return end

    -- 고를 패턴이 없으면(멀거나 간격 중) 다가간다. 콤보 거리 안쪽이면 멈춰서 바라본다
    if Core.DistanceTo(targetActor) > cfg.comboRange * 0.75 then
        Core.MoveToward(targetActor.Location)
    else
        Core.FaceLocation(targetActor.Location)
        Core.Stop()
    end
end

Core.InstallMessages()
