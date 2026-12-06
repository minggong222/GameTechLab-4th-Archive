-- 보스 골렘 (DropZoneBoss의 FoundryGolem). BossRobot.lua와 같은 흐름(등장 → 1페이즈 → 체력 50%에서 전환 → 2페이즈)이지만
-- 패턴은 애니메이션 몽타주로 돈다. 몽타주는 애님 블루프린트(Animations/BossGolem.animblueprint)의 FullBody 슬롯에서 재생된다.
-- 등장·페이즈 전환 포효와 경직·사망은 블루프린트 상태 머신(IsRaging / IsHit / IsDead)을 그대로 쓴다.
--
-- 패턴 (시간은 몽타주 기준, AnimRate로 나눈다):
--   약  콤보        GolemComboLight  Attack3 정타·역타 → Attack2 훅 3타 (0.30 / 0.93 / 1.57초), 정면
--   약  2연타       GolemQuickJab    Attack3만 (0.30 / 0.93초). 짧게 끊어서 콤보와 헷갈리게 한다, 정면
--   약  휘두르기    GolemSweep       Attack1 큰 가로 휘두르기 (0.97초). 휘두르기 전에 빠르게 돌아서 옆·뒤도 친다
--   약  발 구르기   GolemStomp       왼발로 바닥을 굴러 주변을 밀어낸다 (0.68초). 붙어 있는 대상용, 2페이즈는 고리 충격파
--   강  점프 내려찍기 GolemHammerSlam 대상이 갈 곳을 내다보고 뛰어올라 찍는다 (1.02초), 2페이즈는 충격파
--   강  도약 강타   GolemLeapSmash   Attack4 루트 모션으로 약 3m 뛰어들어 찍는다 (1.40초)
--   강  회전 후려치기 GolemSpin       망치를 뒤로 감았다가 한 바퀴 돌며 휘두른다 (0.60~1.10초, 망치가 지나가는 각도로 판정)
--   강  지면 충격파 GolemPound       제자리에서 찍어 대상 쪽으로 바닥을 타고 가는 충격파 3줄(2페이즈 5줄)을 보낸다 (1.02초)
--   강  2연속 내려찍기 GolemDoublePound 앞 오른쪽을 한 번 찍고, 다시 겨눠 정면을 크게 한 번 더 (0.72 / 1.52초)
--
-- 두뇌 (단조롭지 않게, 플레이어를 읽고 대응한다):
--   대상 읽기   속도(내다보기), 평균 거리(멀리서 쏘는지), 뒤·옆에 붙은 시간, 바짝 붙은 시간, 다가오는/멀어지는 속도,
--               강공격을 피한 비율(dodge), 최근에 받은 피해(burst), 마지막으로 맞힌 뒤 지난 시간, 대상 체력
--   패턴 고르기 거리·각도로 쓸 수 있는 패턴만 남기고, 위 상황으로 가중치를 곱한 뒤 랜덤:
--               뒤·옆 → 휘두르기·회전 / 바짝 붙음 → 발 구르기 / 멀리서 쏨 → 지면 충격파·도약·점프 / 다가옴 → 빠른 2연타·휘두르기
--               피하기를 잘하면 → 2연속 내려찍기(다시 겨눈다)와 내다보기가 정확해진다 / 몰아치면 → 회전·발 구르기로 떼어낸다
--               약공격 3번 뒤에는 강공격만, 강공격 2번 뒤에는 약공격 쪽으로, 같은 패턴·ABAB 반복은 확률이 준다
--   이어 치기   패턴 끝 무렵 상황을 다시 보고 다음 패턴으로 바로 잇는다 (FOLLOW_UPS). 1페이즈 1번, 2페이즈 2번까지
--               예: 콤보 → 물러나면 점프 내려찍기, 뒤로 돌면 회전 / 점프 착지 → 다가오면 발 구르기 / 2페이즈 점프 → 또 점프
--   공격성      오래 못 맞히거나, 몰아쳐 맞거나, 대상 체력이 낮으면 오른다. 패턴 간격·간보기·이어 치기·강공격 비중이 따라 변한다
--   간보기      패턴 사이에 가끔 옆걸음으로 돈다. 대상이 옆으로 가는 쪽으로 따라 돌며 앞을 막고, 멀면 다가가고, 붙으면 바로 친다
--   추격        멀리 있으면 뛰어서(MoveSpeed 버프) 다가간다. 정면 패턴은 대상이 앞쪽 frontAngle 안에 있어야 쓴다 (아니면 돌아선다)
--
-- 경직: 약공격(발 구르기 제외)과 강공격 준비 동작 중에는 경직으로 끊긴다. 찍는 순간·도는 동안·도약 강타 전체는 State.SuperArmor.
-- 기절(그로기): 받은 피해가 기절 게이지(groggyMax)를 채우면 무릎을 꿇고 groggyRecoverAt초 동안 무방비가 된다 (GolemGroggy).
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
--               약 Ability.Golem.Light.*  GolemComboLight(.Combo) GolemQuickJab(.Jab) GolemSweep(.Sweep) GolemStomp(.Stomp)
--               강 Ability.Golem.Heavy.*  GolemHammerSlam(.Slam) GolemLeapSmash(.Leap) GolemSpin(.Spin) GolemPound(.Pound)
--                                         GolemDoublePound(.DoublePound) — 각자 쿨다운 Cooldown.<이름>
--               GolemGroggy      (Ability.Boss.Groggy, State.Groggy + State.SuperArmor 동안 다른 패턴 금지)
--   이펙트      GE_GolemPhase2 (무한): Boss.Phase2, MoveSpeed ×1.2, AnimRate ×1.15, CooldownScale ×0.7
--               GE_GolemPatternCooldown: 패턴 사이 간격 (Cooldown.Boss.Pattern)
--               GE_GolemCharge (무한, 켜고 끈다): Boss.Charging, MoveSpeed ×chargeSpeedScale (멀리서 뛰어 다가갈 때)
-- 새 클립은 Tools/EnemyTest/anim_retarget/make_golem_attacks.py가 굽는다 (pound / double / stomp / spin).

local Attributes = require("GAS/Attributes")
local Effect = require("GAS/Effect")
local Ability = require("GAS/Ability")
local AbilitySystem = require("GAS/AbilitySystem")
local Combat = require("GAS/Combat")
local Core = require("Enemy/EnemyCore")

local atan2 = math.atan2 or math.atan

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

    -- 패턴 사이 간격 (초, 랜덤, CooldownScale 배, 공격성이 높을수록 짧다)
    gapMin = 0.5,
    gapMax = 1.3,
    stalkChance = 0.35,         -- 패턴이 끝난 뒤 옆걸음으로 간을 볼 확률 (공격성이 높을수록 준다)
    stalkMin = 0.8,
    stalkMax = 1.8,
    stalkSpeedScale = 0.45,
    stalkPunishRange = 2.6,     -- 간을 보는 중 이보다 가까이 오면 바로 친다
    stalkKeepDistance = 5.0,    -- 간을 보는 중 이보다 멀면 다가가며 돈다

    -- 대상 읽기
    readVelocitySmoothing = 0.2,
    readDistanceSmoothing = 3.0,
    frontAngle = 70,            -- 정면 패턴은 대상이 이 각도 안에 있을 때만
    behindAngle = 105,          -- 이보다 벗어나면 뒤에 있다고 본다
    hugDistance = 2.3,          -- 바짝 붙었다고 보는 거리
    kiteDistance = 9.0,         -- 평균 거리가 이보다 멀면 멀리서 싸운다고 본다
    leadMin = 0.35,             -- 내다보기 정확도 (피하기 비율 0일 때 ~ 1일 때 1.0)
    maxLead = 4.5,              -- 내다보는 최대 거리 (m)
    burstDecay = 1.5,           -- 최근에 받은 피해가 초당 이만큼 준다

    -- 공격성 (0~1)
    aggressionBase = 0.2,
    aggressionPhase2 = 0.25,
    aggressionPerIdle = 0.025,  -- 못 맞힌 시간 1초마다 (최대 aggressionIdleMax)
    aggressionIdleMax = 0.3,
    aggressionPerBurst = 0.04,  -- 최근에 받은 피해 1마다 (최대 aggressionBurstMax)
    aggressionBurstMax = 0.25,
    aggressionLowTarget = 0.15, -- 대상 체력이 35% 아래면

    -- 이어 치기
    maxChain = 1,               -- 2페이즈는 maxChainPhase2
    maxChainPhase2 = 2,

    -- 추격
    chargeDistance = 11.0,      -- 이보다 멀면 뛰기 시작
    chargeStop = 7.0,           -- 이보다 가까워지면 걷기
    chargeSpeedScale = 2.8,

    -- 약공격: 3타 콤보. 판정은 앞쪽 부채꼴
    comboMontage = "Animations/GolemComboLight.animmontage",
    comboLength = 2.77,
    comboRange = 3.8,
    comboHits = {
        { time = 0.30, forward = 1.4, radius = 2.6, halfAngle = 80, damage = 1 },
        { time = 0.93, forward = 1.6, radius = 2.8, halfAngle = 80, damage = 1 },
        { time = 1.57, forward = 2.2, radius = 3.4, halfAngle = 70, damage = 2 },
    },
    telegraphLead = 0.3,        -- 약공격 판정 이만큼 전에 바닥 예고
    comboTrackFrom = 1.0,       -- 마지막 훅 전에 대상 쪽으로 천천히 돈다
    comboTrackTo = 1.35,
    comboChainAt = 2.35,
    comboRecover = 0.15,

    -- 약공격: 빠른 2연타 (Attack3)
    jabMontage = "Animations/GolemQuickJab.animmontage",
    jabRange = 3.3,
    jabHits = {
        { time = 0.30, forward = 1.4, radius = 2.6, halfAngle = 80, damage = 1 },
        { time = 0.93, forward = 1.6, radius = 2.8, halfAngle = 80, damage = 1 },
    },
    jabTrackFrom = 0.45,
    jabTrackTo = 0.75,
    jabChainAt = 1.15,
    jabEnd = 1.5,
    jabRecover = 0.1,

    -- 약공격: 큰 가로 휘두르기 (Attack1). 휘두르기 전까지 빠르게 대상 쪽으로 돈다 → 옆·뒤도 친다
    sweepMontage = "Animations/GolemSweep.animmontage",
    sweepRange = 3.8,
    sweepTurnRate = 420.0,
    sweepTrackTo = 0.75,
    sweepHit = { time = 0.97, forward = 1.0, radius = 4.6, halfAngle = 115, damage = 2 },
    sweepChainAt = 1.7,
    sweepEnd = 2.3,
    sweepRecover = 0.15,

    -- 약공격: 발 구르기. 몸 주변 원 판정 + 밀어내기 (붙어 있는 대상을 떼어낸다)
    stompMontage = "Animations/GolemStomp.animmontage",
    stompRange = 3.2,
    stompImpact = 0.68,
    stompArmorFrom = 0.3,
    stompRadius = 3.4,
    stompDamage = 1,
    stompPush = 8.0,
    stompShake = 0.4,
    stompCooldown = 3.0,
    stompWaveBolts = 8,         -- 2페이즈 고리 충격파
    stompWaveSpeed = 6.5,
    stompChainAt = 1.1,
    stompLength = 1.6,
    stompRecover = 0.1,

    -- 강공격: 점프 내려찍기. 시작할 때 대상이 착지 무렵 있을 곳을 내다보고 착지 지점을 정한다(예고 원)
    -- 점프 높이는 클립에 있고 앞으로 가는 거리만 스크립트가 캡슐을 옮긴다 (make_golem_attacks.py의 SLAM_TAKEOFF/SLAM_LAND와 같은 값)
    slamMontage = "Animations/GolemHammerSlam.animmontage",
    slamLength = 2.73,
    slamMin = 1.2,
    slamMax = 9.0,
    slamImpact = 1.02,
    slamTakeoff = 0.50,
    slamLand = 1.00,
    slamMaxTravel = 6.5,
    slamArmorFrom = 0.45,
    slamForward = 2.3,          -- 착지한 몸에서 망치 머리까지 (판정 원 중심)
    slamRight = 0.37,
    slamRadius = 3.0,
    slamDamage = 3,
    slamShake = 0.6,
    slamCooldown = 4.0,
    slamWaveBolts = 10,
    slamWaveSpeed = 7.5,
    slamChainAt = 1.6,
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
    leapChainAt = 2.1,
    leapRecover = 0.3,

    -- 강공격: 회전 후려치기. 망치 각도(몸 앞 기준, 오른쪽 +) = spinHammerAngle + 회전각 (make_golem_attacks.py SPIN_* 와 같은 값)
    spinMontage = "Animations/GolemSpin.animmontage",
    spinRange = 3.6,
    spinFrom = 0.60,
    spinTo = 1.10,
    spinWindYaw = 35.0,
    spinEndYaw = -360.0,
    spinHammerAngle = 97.0,
    spinArmorFrom = 0.4,
    spinRadius = 3.6,
    spinDamage = 2,
    spinCooldown = 7.0,
    spinChainAt = 1.45,
    spinLength = 1.9,
    spinRecover = 0.2,

    -- 강공격: 지면 충격파. 제자리 내려찍기 + 대상 쪽으로 바닥을 타고 가는 충격파
    poundMontage = "Animations/GolemPound.animmontage",
    poundMin = 5.5,
    poundMax = 24.0,
    poundImpact = 1.02,
    poundAimAt = 0.6,           -- 이때까지 대상 쪽으로 돌고, 여기서 방향을 정해 예고한다
    poundTurnRate = 200.0,
    poundArmorFrom = 0.5,
    poundForward = 2.35,
    poundRight = 0.29,
    poundRadius = 2.4,
    poundDamage = 2,
    poundShake = 0.5,
    poundWaves = 3,             -- 2페이즈 poundWavesPhase2
    poundWavesPhase2 = 5,
    poundSpread = 16.0,         -- 줄 사이 각도 (도)
    poundWaveSpeed = 12.0,
    poundWaveLength = 24.0,
    poundWaveRadius = 0.9,
    poundWaveDamage = 2,
    poundCooldown = 6.0,
    poundChainAt = 1.7,
    poundLength = 2.6,
    poundRecover = 0.2,

    -- 강공격: 2연속 내려찍기. 1타 뒤 다시 대상 쪽으로 겨눠 2타 (1타를 피하고 들어오는 대상을 잡는다)
    doubleMontage = "Animations/GolemDoublePound.animmontage",
    doubleRange = 4.8,
    doubleHit1 = { time = 0.72, forward = 2.10, right = 0.84, radius = 2.2, damage = 2 },
    doubleHit2 = { time = 1.52, forward = 2.60, right = 0.08, radius = 3.0, damage = 3 },
    doubleLead = 0.35,          -- 판정 이만큼 전에 예고
    doubleTrackFrom = 0.85,
    doubleTrackTo = 1.17,       -- 여기서 2타 지점을 정한다 (= 2타 - doubleLead)
    doubleTurnRate = 170.0,
    doubleShake = 0.5,
    doubleWaveBolts = 8,
    doubleWaveSpeed = 7.0,
    doubleCooldown = 6.0,
    doubleChainAt = 2.1,
    doubleLength = 2.85,
    doubleRecover = 0.2,

    -- 기절 (그로기)
    groggyMontage = "Animations/GolemGroggy.animmontage",
    groggyLength = 6.0,         -- 몽타주 길이 (무릎 꿇기 1.0초 + 버티기 3.6초 + 일어나기 1.4초)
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
local brain         -- 패턴 기록, 대상 읽기, 간보기 상태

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

local ChargeEffect = Effect.Infinite({
    name = "GE_GolemCharge",
    grantedTags = { "Boss.Charging" },
    modifiers = {
        { attribute = "MoveSpeed", op = "Multiply", magnitude = function() return cfg.chargeSpeedScale end },
    },
})

-- ---------- 공용 ----------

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

local function Clamp(x, a, b)
    return math.max(a, math.min(b, x))
end

local function Lerp(a, b, t)
    return a + (b - a) * t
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

-- location이 몸 앞에서 몇 도 벗어났는지 (오른쪽 +, -180~180)
local function AngleTo(location)
    local d = Core.Horizontal(location - obj.Location)
    if d:Length() < 0.001 then return 0.0 end
    return math.deg(atan2(d:Dot(Right()), d:Dot(Forward())))
end

-- cfg.turnRate 대신 rate(도/초)로 돈다
local function TurnToward(location, rate, dt)
    local d = Core.Horizontal(location - obj.Location)
    if d:Length() < 0.001 then return end
    local want = math.deg(atan2(d.y, d.x))
    local current = obj.Rotation.yaw
    local delta = (want - current + 180.0) % 360.0 - 180.0
    local step = rate * dt
    if math.abs(delta) > step then want = current + (delta > 0.0 and step or -step) end
    obj.Rotation = FRotator(0.0, want, 0.0)
end

local function SetPatternCooldown(seconds)
    asc:RemoveEffectsByName(PatternCooldown.name)
    if seconds > 0.0 then
        asc:ApplyEffectToSelf(PatternCooldown, { setByCaller = { Duration = seconds } })
    end
end

local function SetCharging(on)
    local active = asc:HasTag("Boss.Charging")
    if on and not active then
        asc:ApplyEffectToSelf(ChargeEffect)
    elseif not on and active then
        asc:RemoveEffectsByName(ChargeEffect.name)
    end
end

-- ---------- 대상 읽기 ----------

local function NewRead()
    return {
        vel = FVector(0.0, 0.0, 0.0), lastPos = nil,
        dist = 99.0, avgDist = 6.0, angle = 0.0,
        behindTime = 0.0, hugTime = 0.0, closing = 0.0,
        dodge = 0.3, burst = 0.0, sinceLanded = 0.0,
        targetHealth = 1.0, healthTimer = 0.0,
    }
end

local function UpdateRead(t, dt)
    local r = brain.read
    r.sinceLanded = r.sinceLanded + dt
    r.burst = math.max(0.0, r.burst - cfg.burstDecay * dt)
    if not t or not t:IsValid() then
        r.lastPos = nil
        return
    end
    local pos = t.Location
    if r.lastPos and dt > 0.0 then
        local v = Core.Horizontal(pos - r.lastPos) * (1.0 / dt)
        if v:Length() < 40.0 then -- 순간이동(리스폰 등)은 버린다
            r.vel = r.vel + (v - r.vel) * (1.0 - math.exp(-dt / cfg.readVelocitySmoothing))
        end
    end
    r.lastPos = pos
    r.dist = Core.DistanceTo(t)
    r.avgDist = r.avgDist + (r.dist - r.avgDist) * (1.0 - math.exp(-dt / cfg.readDistanceSmoothing))
    r.angle = math.abs(AngleTo(pos))
    if r.angle > cfg.behindAngle and r.dist < 7.0 then
        r.behindTime = r.behindTime + dt
    else
        r.behindTime = math.max(0.0, r.behindTime - dt * 2.0)
    end
    if r.dist < cfg.hugDistance then
        r.hugTime = r.hugTime + dt
    else
        r.hugTime = math.max(0.0, r.hugTime - dt * 2.0)
    end
    r.closing = -r.vel:Dot(Core.DirectionTo(pos)) -- + 다가온다, - 멀어진다
    r.healthTimer = r.healthTimer - dt
    if r.healthTimer <= 0.0 then
        r.healthTimer = 0.5
        local targetAsc = AbilitySystem.Find(t)
        if targetAsc then
            local maxHealth = targetAsc:Get("MaxHealth", 0)
            if maxHealth > 0 then r.targetHealth = targetAsc:Get("Health", maxHealth) / maxHealth end
        end
    end
end

-- 대상이 lead초 뒤 있을 곳. 피하기를 잘할수록 정확하게 내다본다
local function Predict(t, lead)
    local r = brain.read
    local skill = Clamp(cfg.leadMin + (1.0 - cfg.leadMin) * r.dodge, 0.0, 1.0)
    local offset = r.vel * (lead * skill)
    local length = offset:Length()
    if length > cfg.maxLead then offset = offset * (cfg.maxLead / length) end
    return t.Location + offset
end

local function Aggression()
    local r = brain.read
    local a = cfg.aggressionBase + (IsPhase2() and cfg.aggressionPhase2 or 0.0)
    a = a + math.min(cfg.aggressionIdleMax, r.sinceLanded * cfg.aggressionPerIdle)
    a = a + math.min(cfg.aggressionBurstMax, r.burst * cfg.aggressionPerBurst)
    if r.targetHealth < 0.35 then a = a + cfg.aggressionLowTarget end
    return Clamp(a, 0.0, 1.0)
end

local function Landed()
    brain.read.sinceLanded = 0.0
end

-- 강공격 결과로 피하기 비율을 배운다. 예고가 뜰 때 원 안에 있었는데 맞지 않았으면 피한 것
local function NoteDodge(wasInside, hit)
    local r = brain.read
    local sample = hit and 0.0 or (wasInside and 1.0 or nil)
    if sample then r.dodge = r.dodge + (sample - r.dodge) * 0.25 end
end

local function InsideCircle(t, center, radius)
    return t and t:IsValid() and Core.Horizontal(t.Location - center):Length() <= radius
end

-- ---------- 연출·판정 ----------

-- 패턴이 끝난 뒤: seconds초 멈추고, 랜덤한 패턴 간격을 건다. 가끔은 간을 본다
local function Recover(seconds)
    local a = Aggression()
    local scale = asc:Get("CooldownScale", 1)
    SetPatternCooldown(RandomRange(cfg.gapMin, cfg.gapMax) * scale * Lerp(1.15, 0.45, a))
    Core.Recover(seconds)
    brain.chain = 0
    if math.random() < cfg.stalkChance * (1.3 - a) then
        brain.stalkTime = RandomRange(cfg.stalkMin, cfg.stalkMax) * scale
        brain.stalkSide = math.random() < 0.5 and -1 or 1
    end
end

local function PlayMontage(path)
    SetCharging(false)
    Core.Stop()
    Core.PlayMontage(path, Rate())
end

local function StopMontage(blendOut)
    pcall(function()
        local graph = obj:GetAnimGraph()
        if graph then graph:StopMontage("FullBody", blendOut or 0.2) end
    end)
end

-- 원 판정 + 데칼·소리·흔들림. 맞힌 대상이 있으면 true
local function Impact(center, radius, damage, shake)
    local hits = Core.DamageInRadius(center, radius, cfg.targetTag, damage, obj)
    Core.SpawnGroundDecal(center, radius, 0.45, Core.COLOR_DANGER, Core.RING_TEXTURE, { 0.0, 0.02, 0.1, 0.3 })
    Core.PlaySound(cfg.impactSound, center, 1.0, 0.5)
    Core.ActivateFx(cfg.impactFx)
    Core.Shake(shake)
    Core.HitStop(0.07)
    if #hits > 0 then Landed() end
    return #hits > 0
end

-- 앞쪽 부채꼴(반지름 radius, 반각 halfAngle도) 안의 대상에게 피해. 부채꼴 원점은 몸 중심
local function SweepHit(hit)
    local forward = Forward()
    local center = obj.Location
    local landed = false
    for _, actor in ipairs(Core.FindInCylinder(center, hit.forward + hit.radius * 0.5, cfg.targetTag)) do
        local offset = Core.Horizontal(actor.Location - center)
        local distance = offset:Length()
        -- 큰 몸(메카)은 몸 가장자리가 부채꼴에 걸려도 맞는다
        local extra = Core.BodyExtra(actor)
        local widen = distance > 0.01 and math.atan(extra, distance) or 0.0
        local inside = distance < 1.0 + extra
            or offset:Normalize():Dot(forward) >= math.cos(math.min(math.pi, math.rad(hit.halfAngle) + widen))
        if inside and actor:IsValid() then
            if Combat.ApplyDamage(obj, actor, hit.damage, forward) then
                Core.Shake(0.15 * hit.damage)
                landed = true
            end
        end
    end
    if landed then Landed() end
    return landed
end

-- 바닥 원 중심에서 사방으로 퍼지는 충격파
local function RingWave(center, count, speed, startRadius)
    for i = 1, count do
        local angle = 2.0 * math.pi * (i - 1) / count
        local direction = FVector(math.cos(angle), math.sin(angle), 0.0)
        Core.FireGroundProjectile({
            from = center + direction * startRadius,
            direction = direction,
            speed = speed,
            radius = 0.6,
            damage = 1,
            lifetime = 2.5,
            color = Core.COLOR_DANGER,
        })
    end
end

local function Roar(pushPlayers)
    Core.Stop()
    StopMontage(0.15)
    SetCharging(false)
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

-- ---------- 어빌리티 공용 조각 ----------

local StartPattern, PickFollowUp -- 패턴 선택 절에서 정의한다 (이어 치기용)

-- 몽타주 시각 montageTime에 상황을 다시 보고, 고를 만한 다음 패턴이 있으면 지금 패턴을 끝내고 바로 잇는다
local function ChainAt(self, from, montageTime)
    self:Delay(At(montageTime), function()
        local t = self.data.target
        local nextName = PickFollowUp(from, t)
        if nextName then
            self.data.chained = true
            self:End()
            StartPattern(nextName, t, true)
        end
    end)
end

-- 부채꼴 타격 목록: 판정마다 바닥 예고 + SweepHit
local function ScheduleSweepHits(self, hits)
    for _, hit in ipairs(hits) do
        self:Delay(At(math.max(0.0, hit.time - cfg.telegraphLead)), function()
            Core.ShowTelegraph(LocalPoint(hit.forward, 0.0), hit.radius * 0.75, At(cfg.telegraphLead), Core.COLOR_WARN)
        end)
        self:Delay(At(hit.time), function() SweepHit(hit) end)
    end
end

-- 경직으로 끊긴 패턴 정리
local function OnInterrupted(self, cancelled, extra)
    if cancelled then
        StopMontage(0.15)
        Core.Stop()
        if not Core.IsDead() and asc:HasTag("State.Stunned") then Recover(cfg.hitStun + (extra or 0.3)) end
    end
end

-- 몽타주 시각 from~to 동안 대상 쪽으로 돈다
local function TrackTarget(self, from, to, rate, dt, lead)
    local t = self.data.target
    local time = self.elapsed * Rate()
    if t and t:IsValid() and time >= from and time <= to then
        local location = lead and Predict(t, lead) or t.Location
        if rate then TurnToward(location, rate, dt) else Core.FaceLocation(location) end
    end
end

local function FinishAfter(self, montageTime, recover, blendOut)
    self:Delay(At(montageTime), function()
        if blendOut then StopMontage(blendOut) end
        Core.Stop()
        Recover(recover)
        self:End()
    end)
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

-- ---------- 어빌리티: 약공격 ----------

local Combo = Ability.Define({
    name = "GolemComboLight",
    tags = { "Ability.Golem.Light.Combo" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        Core.FaceLocation(targetActor.Location, true)
        PlayMontage(cfg.comboMontage)
        ScheduleSweepHits(self, cfg.comboHits)
        ChainAt(self, "combo", cfg.comboChainAt)
        FinishAfter(self, cfg.comboLength, cfg.comboRecover)
    end,

    OnTick = function(self, dt)
        TrackTarget(self, cfg.comboTrackFrom, cfg.comboTrackTo, nil, dt)
    end,

    OnEnd = function(self, cancelled) OnInterrupted(self, cancelled) end,
})

local Jab = Ability.Define({
    name = "GolemQuickJab",
    tags = { "Ability.Golem.Light.Jab" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        Core.FaceLocation(targetActor.Location, true)
        PlayMontage(cfg.jabMontage)
        ScheduleSweepHits(self, cfg.jabHits)
        ChainAt(self, "jab", cfg.jabChainAt)
        FinishAfter(self, cfg.jabEnd, cfg.jabRecover, 0.25)
    end,

    OnTick = function(self, dt)
        TrackTarget(self, cfg.jabTrackFrom, cfg.jabTrackTo, nil, dt)
    end,

    OnEnd = function(self, cancelled) OnInterrupted(self, cancelled) end,
})

local Sweep = Ability.Define({
    name = "GolemSweep",
    tags = { "Ability.Golem.Light.Sweep" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        PlayMontage(cfg.sweepMontage)
        local hit = cfg.sweepHit
        self:Delay(At(hit.time - cfg.telegraphLead - 0.1), function()
            Core.ShowTelegraph(obj.Location, hit.forward + hit.radius * 0.5, At(cfg.telegraphLead + 0.1), Core.COLOR_WARN)
        end)
        self:Delay(At(hit.time), function() SweepHit(hit) end)
        ChainAt(self, "sweep", cfg.sweepChainAt)
        FinishAfter(self, cfg.sweepEnd, cfg.sweepRecover, 0.35)
    end,

    -- 휘두르기 전까지 빠르게 돌아선다 (뒤에 있던 대상도 친다)
    OnTick = function(self, dt)
        TrackTarget(self, 0.0, cfg.sweepTrackTo, cfg.sweepTurnRate, dt)
    end,

    OnEnd = function(self, cancelled) OnInterrupted(self, cancelled) end,
})

local Stomp = Ability.Define({
    name = "GolemStomp",
    tags = { "Ability.Golem.Light.Stomp" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },
    cooldown = function() return cfg.stompCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        PlayMontage(cfg.stompMontage)
        local impact = At(cfg.stompImpact)
        self:Delay(At(cfg.stompArmorFrom), function()
            self:AddOwnedTag("State.SuperArmor")
            Core.ShowTelegraph(obj.Location, cfg.stompRadius, impact - At(cfg.stompArmorFrom))
        end)
        self:Delay(impact, function()
            self:RemoveOwnedTag("State.SuperArmor")
            local center = obj.Location
            local hit = Impact(center, cfg.stompRadius, cfg.stompDamage, cfg.stompShake)
            -- 맞았든 아니든 원 안의 대상은 밀어낸다
            for _, actor in ipairs(Core.FindInCylinder(center, cfg.stompRadius, cfg.targetTag)) do
                local away = Core.Horizontal(actor.Location - center)
                if away:Length() < 0.1 then away = Forward() end
                pcall(function() actor:Launch((away:Normalize() + FVector(0, 0, 0.6)):Normalize(), cfg.stompPush) end)
            end
            if IsPhase2() then RingWave(center, cfg.stompWaveBolts, cfg.stompWaveSpeed, cfg.stompRadius * 0.6) end
            self.data.struck = hit
        end)
        ChainAt(self, "stomp", cfg.stompChainAt)
        FinishAfter(self, cfg.stompLength, cfg.stompRecover)
    end,

    OnEnd = function(self, cancelled) OnInterrupted(self, cancelled) end,
})

-- ---------- 어빌리티: 강공격 점프 내려찍기 ----------

local Slam = Ability.Define({
    name = "GolemHammerSlam",
    tags = { "Ability.Golem.Heavy.Slam" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },
    cooldown = function() return cfg.slamCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        -- 대상이 착지 무렵 있을 곳을 내다보고 망치 머리가 그곳에 떨어지도록 점프 거리를 정한다 (예고 = 판정)
        local aim = Predict(targetActor, At(cfg.slamLand))
        Core.FaceLocation(aim, true)
        PlayMontage(cfg.slamMontage)
        local distance = Core.Horizontal(aim - obj.Location):Length()
        local travel = Clamp(distance - cfg.slamForward, 0.0, cfg.slamMaxTravel)
        self.data.direction = Forward()
        self.data.speed = travel / At(cfg.slamLand - cfg.slamTakeoff)
        local center = LocalPoint(cfg.slamForward + travel, cfg.slamRight)
        local impact = At(cfg.slamImpact)
        Core.ShowTelegraph(center, cfg.slamRadius, impact)
        local wasInside = InsideCircle(targetActor, center, cfg.slamRadius + 1.0)

        self:Delay(At(cfg.slamArmorFrom), function() self:AddOwnedTag("State.SuperArmor") end)
        self:Delay(impact, function()
            self:RemoveOwnedTag("State.SuperArmor")
            self.data.struck = true
            NoteDodge(wasInside, Impact(center, cfg.slamRadius, cfg.slamDamage, cfg.slamShake))
            if IsPhase2() then RingWave(center, cfg.slamWaveBolts, cfg.slamWaveSpeed, cfg.slamRadius * 0.6) end
        end)
        self:Delay(At(cfg.slamLand), function() Core.Stop() end)
        ChainAt(self, "slam", cfg.slamChainAt)
        FinishAfter(self, cfg.slamLength, cfg.slamRecover)
    end,

    -- 공중에 있는 동안 캡슐을 착지 지점 쪽으로 옮긴다 (벽·캐릭터는 이동 쓸기로 막힌다)
    OnTick = function(self)
        local time = self.elapsed * Rate()
        if self.data.speed > 0.0 and time >= cfg.slamTakeoff and time < cfg.slamLand then
            pcall(function() obj:OverrideGroundVelocity(self.data.direction * self.data.speed) end)
        end
    end,

    OnEnd = function(self, cancelled)
        if cancelled and self.data.struck then
            StopMontage(0.15)
            Core.Stop()
            return
        end
        OnInterrupted(self, cancelled, 0.4)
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
        self.data.target = targetActor
        Core.FaceLocation(Predict(targetActor, At(cfg.leapImpact) * 0.6), true)
        PlayMontage(cfg.leapMontage)
        local center = LocalPoint(cfg.leapForward, cfg.leapRight)
        local impact = At(cfg.leapImpact)
        Core.ShowTelegraph(center, cfg.leapRadius, impact)
        local wasInside = InsideCircle(targetActor, center, cfg.leapRadius + 1.0)

        self:Delay(impact, function()
            NoteDodge(wasInside, Impact(center, cfg.leapRadius, cfg.leapDamage, cfg.leapShake))
        end)
        ChainAt(self, "leap", cfg.leapChainAt)
        FinishAfter(self, cfg.leapLength, cfg.leapRecover)
    end,

    OnEnd = function(self, cancelled)
        if cancelled then StopMontage(0.2) end
    end,
})

-- ---------- 어빌리티: 강공격 회전 후려치기 ----------
-- 몸(액터)은 돌지 않고 메시만 한 바퀴 돈다. 망치가 지나간 각도에 있는 대상을 한 번씩 친다.

local function SpinYaw(time)
    if time <= cfg.spinFrom then return cfg.spinWindYaw end
    if time >= cfg.spinTo then return cfg.spinEndYaw end
    return cfg.spinWindYaw + (cfg.spinEndYaw - cfg.spinWindYaw) * (time - cfg.spinFrom) / (cfg.spinTo - cfg.spinFrom)
end

-- 각도가 prev → current로 줄어드는 동안 angle을 지났는지
local function SweptPast(prev, current, angle)
    return (prev - angle) % 360.0 <= prev - current
end

local Spin = Ability.Define({
    name = "GolemSpin",
    tags = { "Ability.Golem.Heavy.Spin" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },
    cooldown = function() return cfg.spinCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        self.data.hit = {}
        self.data.prevAngle = cfg.spinHammerAngle + cfg.spinWindYaw
        PlayMontage(cfg.spinMontage)
        self:Delay(At(0.15), function()
            Core.ShowTelegraph(obj.Location, cfg.spinRadius, At(cfg.spinFrom - 0.15))
        end)
        self:Delay(At(cfg.spinArmorFrom), function() self:AddOwnedTag("State.SuperArmor") end)
        self:Delay(At(cfg.spinTo), function()
            self:RemoveOwnedTag("State.SuperArmor")
            self.data.struck = true
        end)
        ChainAt(self, "spin", cfg.spinChainAt)
        FinishAfter(self, cfg.spinLength, cfg.spinRecover)
    end,

    OnTick = function(self, dt)
        local time = self.elapsed * Rate()
        if time < cfg.spinFrom or self.data.struck then
            TrackTarget(self, 0.0, cfg.spinFrom * 0.7, nil, dt)
            return
        end
        local current = cfg.spinHammerAngle + SpinYaw(time)
        local prev = self.data.prevAngle
        self.data.prevAngle = current
        for _, actor in ipairs(Core.FindInCylinder(obj.Location, cfg.spinRadius, cfg.targetTag)) do
            local key = actor.UUID
            if actor:IsValid() and not self.data.hit[key] then
                local close = Core.Horizontal(actor.Location - obj.Location):Length() < 1.2 + Core.BodyExtra(actor)
                if close or SweptPast(prev, current, AngleTo(actor.Location)) then
                    self.data.hit[key] = true
                    local away = Core.Horizontal(actor.Location - obj.Location):Normalize()
                    if Combat.ApplyDamage(obj, actor, cfg.spinDamage, away) then
                        Core.Shake(0.3)
                        Core.HitStop(0.05)
                        Landed()
                    end
                end
            end
        end
    end,

    OnEnd = function(self, cancelled)
        if cancelled and self.data.struck then
            StopMontage(0.15)
            return
        end
        OnInterrupted(self, cancelled, 0.4)
    end,
})

-- ---------- 어빌리티: 강공격 지면 충격파 ----------

local Pound = Ability.Define({
    name = "GolemPound",
    tags = { "Ability.Golem.Heavy.Pound" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },
    cooldown = function() return cfg.poundCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        Core.FaceLocation(targetActor.Location, true)
        PlayMontage(cfg.poundMontage)
        local impact = At(cfg.poundImpact)
        -- 겨누기: 이때 방향을 정하고 충격파 길을 예고한다. 충격파가 대상에게 닿을 무렵의 위치를 내다본다
        self:Delay(At(cfg.poundAimAt), function()
            local t = self.data.target
            local center = LocalPoint(cfg.poundForward, cfg.poundRight)
            self.data.center = center
            local aim = Forward()
            if t and t:IsValid() then
                local travel = Core.Horizontal(t.Location - center):Length() / cfg.poundWaveSpeed
                local predicted = Predict(t, impact - At(cfg.poundAimAt) + travel)
                local d = Core.Horizontal(predicted - center)
                if d:Length() > 0.5 then aim = d:Normalize() end
            end
            local count = IsPhase2() and cfg.poundWavesPhase2 or cfg.poundWaves
            local base = math.deg(atan2(aim.y, aim.x))
            self.data.directions = {}
            for i = 1, count do
                local yaw = math.rad(base + (i - (count + 1) / 2) * cfg.poundSpread)
                local direction = FVector(math.cos(yaw), math.sin(yaw), 0.0)
                self.data.directions[i] = direction
                Core.ShowLineTelegraph(center + direction * 1.0, direction, cfg.poundWaveLength * 0.6, cfg.poundWaveRadius * 2.0,
                    impact - At(cfg.poundAimAt))
            end
        end)
        self:Delay(At(cfg.poundArmorFrom), function() self:AddOwnedTag("State.SuperArmor") end)
        self:Delay(impact, function()
            self:RemoveOwnedTag("State.SuperArmor")
            self.data.struck = true
            local center = self.data.center or LocalPoint(cfg.poundForward, cfg.poundRight)
            Impact(center, cfg.poundRadius, cfg.poundDamage, cfg.poundShake)
            for _, direction in ipairs(self.data.directions or { Forward() }) do
                Core.FireGroundProjectile({
                    from = center + direction * 1.0,
                    direction = direction,
                    speed = cfg.poundWaveSpeed,
                    radius = cfg.poundWaveRadius,
                    damage = cfg.poundWaveDamage,
                    lifetime = cfg.poundWaveLength / cfg.poundWaveSpeed,
                    color = Core.COLOR_DANGER,
                })
            end
        end)
        ChainAt(self, "pound", cfg.poundChainAt)
        FinishAfter(self, cfg.poundLength, cfg.poundRecover, 0.3)
    end,

    OnTick = function(self, dt)
        TrackTarget(self, 0.0, cfg.poundAimAt, cfg.poundTurnRate, dt)
    end,

    OnEnd = function(self, cancelled)
        if cancelled and self.data.struck then
            StopMontage(0.15)
            return
        end
        OnInterrupted(self, cancelled, 0.4)
    end,
})

-- ---------- 어빌리티: 강공격 2연속 내려찍기 ----------

local DoublePound = Ability.Define({
    name = "GolemDoublePound",
    tags = { "Ability.Golem.Heavy.DoublePound" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },
    cooldown = function() return cfg.doubleCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        Core.FaceLocation(targetActor.Location, true)
        PlayMontage(cfg.doubleMontage)
        local h1, h2 = cfg.doubleHit1, cfg.doubleHit2
        local center1 = LocalPoint(h1.forward, h1.right)
        self:Delay(At(h1.time - cfg.doubleLead), function()
            Core.ShowTelegraph(center1, h1.radius, At(cfg.doubleLead))
        end)
        self:Delay(At(h1.time), function() Impact(center1, h1.radius, h1.damage, cfg.doubleShake * 0.7) end)
        -- 2타: 1타 뒤 다시 겨눈 방향으로 지점을 정한다 (여기서부터 찍을 때까지 경직 면역)
        self:Delay(At(cfg.doubleTrackTo), function()
            local center2 = LocalPoint(h2.forward, h2.right)
            self.data.center2 = center2
            self.data.wasInside = InsideCircle(self.data.target, center2, h2.radius + 1.0)
            Core.ShowTelegraph(center2, h2.radius, At(h2.time - cfg.doubleTrackTo))
            self:AddOwnedTag("State.SuperArmor")
        end)
        self:Delay(At(h2.time), function()
            self:RemoveOwnedTag("State.SuperArmor")
            self.data.struck = true
            local center2 = self.data.center2
            NoteDodge(self.data.wasInside, Impact(center2, h2.radius, h2.damage, cfg.doubleShake))
            if IsPhase2() then RingWave(center2, cfg.doubleWaveBolts, cfg.doubleWaveSpeed, h2.radius * 0.6) end
        end)
        ChainAt(self, "double", cfg.doubleChainAt)
        FinishAfter(self, cfg.doubleLength, cfg.doubleRecover, 0.3)
    end,

    OnTick = function(self, dt)
        TrackTarget(self, cfg.doubleTrackFrom, cfg.doubleTrackTo, cfg.doubleTurnRate, dt, 0.4)
    end,

    OnEnd = function(self, cancelled)
        if cancelled and self.data.struck then
            StopMontage(0.15)
            return
        end
        OnInterrupted(self, cancelled, 0.4)
    end,
})

-- ---------- 어빌리티: 기절 (그로기) ----------
-- 하던 패턴을 끊고 무릎을 꿇는다. 도는 동안 State.Groggy(다른 패턴·페이즈 전환 금지) + State.SuperArmor(경직이 몽타주를 끊지 않게).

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
        SetCharging(false)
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
            brain.lightStreak, brain.heavyStreak, brain.last, brain.prev = 0, 1, nil, nil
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
-- front: 대상이 앞쪽 frontAngle 안에 있어야 쓴다. min/max: 거리(m). cooldown: 개별 쿨다운 태그

local PATTERNS = {
    combo = { tag = "Ability.Golem.Light.Combo", heavy = false, front = true, max = function() return cfg.comboRange end },
    jab = { tag = "Ability.Golem.Light.Jab", heavy = false, front = true, max = function() return cfg.jabRange end },
    sweep = { tag = "Ability.Golem.Light.Sweep", heavy = false, max = function() return cfg.sweepRange end },
    stomp = { tag = "Ability.Golem.Light.Stomp", heavy = false, max = function() return cfg.stompRange end,
        cooldown = "Cooldown.GolemStomp" },
    slam = { tag = "Ability.Golem.Heavy.Slam", heavy = true, front = true, cooldown = "Cooldown.GolemHammerSlam",
        min = function() return cfg.slamMin end, max = function() return cfg.slamMax end },
    leap = { tag = "Ability.Golem.Heavy.Leap", heavy = true, front = true, cooldown = "Cooldown.GolemLeapSmash",
        min = function() return cfg.leapMin end, max = function() return cfg.leapMax end },
    spin = { tag = "Ability.Golem.Heavy.Spin", heavy = true, cooldown = "Cooldown.GolemSpin",
        max = function() return cfg.spinRange end },
    pound = { tag = "Ability.Golem.Heavy.Pound", heavy = true, front = true, cooldown = "Cooldown.GolemPound",
        min = function() return cfg.poundMin end, max = function() return cfg.poundMax end },
    double = { tag = "Ability.Golem.Heavy.DoublePound", heavy = true, front = true, cooldown = "Cooldown.GolemDoublePound",
        max = function() return cfg.doubleRange end },
}
local PATTERN_ORDER = { "combo", "jab", "sweep", "stomp", "slam", "leap", "spin", "pound", "double" }

local function Available(name, ignoreCooldown)
    local p = PATTERNS[name]
    local r = brain.read
    if p.min and r.dist < p.min() then return false end
    if p.max and r.dist > p.max() then return false end
    if p.front and r.angle > cfg.frontAngle then return false end
    if p.cooldown and not ignoreCooldown and asc:HasTag(p.cooldown) then return false end
    return true
end

local function Weights()
    local r = brain.read
    local a = Aggression()
    local w = {}
    local base = {
        combo = 1.0,
        jab = 0.7,
        sweep = 0.45,
        stomp = 0.2,
        slam = 0.5 + 0.3 * brain.lightStreak,
        leap = 0.6 + (r.dist - cfg.leapMin) * 0.25,
        spin = 0.25,
        pound = 0.35 + math.max(0.0, r.dist - 6.0) * 0.08,
        double = 0.45,
    }
    for _, name in ipairs(PATTERN_ORDER) do
        if Available(name) then w[name] = base[name] end
    end

    local function Scale(name, factor)
        if w[name] then w[name] = w[name] * factor end
    end

    -- 옆·뒤로 돌면 돌아서며 치는 패턴, 바짝 붙으면 떼어내는 패턴
    if r.angle > cfg.behindAngle then
        Scale("sweep", 3.0); Scale("spin", 2.5); Scale("stomp", 1.5)
    elseif r.angle > cfg.frontAngle * 0.6 then
        Scale("sweep", 2.0)
    end
    if r.behindTime > 1.0 then Scale("spin", 1.8) end
    if r.hugTime > 0.8 then
        Scale("stomp", 3.0); Scale("jab", 1.4)
    end
    -- 멀리서 싸우면 거리를 좁히거나 멀리 닿는 패턴
    if r.avgDist > cfg.kiteDistance then
        Scale("pound", 2.2); Scale("leap", 1.5); Scale("slam", 1.3)
    end
    -- 다가오면 빠른 패턴으로 맞받아치고, 물러나면 뛰어든다
    if r.closing > 3.0 and r.dist < 6.0 then
        Scale("jab", 1.6); Scale("sweep", 1.4)
    elseif r.closing < -2.5 then
        Scale("slam", 1.5); Scale("leap", 1.3); Scale("pound", 1.3)
    end
    -- 강공격을 잘 피하면 다시 겨누는 2연속 내려찍기로, 한 번에 읽히는 점프는 덜
    if r.dodge > 0.5 then
        Scale("double", 1.6); Scale("slam", 0.8)
    end
    -- 몰아쳐 맞으면 떼어낸다
    if r.burst > 5.0 then
        Scale("spin", 2.0); Scale("stomp", 1.6)
    end
    -- 공격성이 높을수록 강공격
    for name, p in pairs(PATTERNS) do
        if p.heavy then Scale(name, 1.0 + a * 0.8) end
    end

    -- 약공격 3번 뒤에는 강공격만, 강공격 2번 뒤에는 약공격 쪽으로
    local hasLight, hasHeavy = false, false
    for name in pairs(w) do
        if PATTERNS[name].heavy then hasHeavy = true else hasLight = true end
    end
    if brain.lightStreak >= 3 and hasHeavy then
        for name in pairs(w) do if not PATTERNS[name].heavy then w[name] = nil end end
    elseif brain.heavyStreak >= 2 and hasLight then
        for name in pairs(w) do if PATTERNS[name].heavy then w[name] = nil end end
    end
    -- 같은 패턴, ABAB 반복은 덜
    if brain.last then Scale(brain.last, 0.4) end
    if brain.prev then Scale(brain.prev, 0.7) end
    return w
end

local function Record(name)
    brain.prev = brain.last
    brain.last = name
    if PATTERNS[name].heavy then
        brain.heavyStreak = brain.heavyStreak + 1
        brain.lightStreak = 0
    else
        brain.lightStreak = brain.lightStreak + 1
        brain.heavyStreak = 0
    end
end

StartPattern = function(name, targetActor, chained)
    local p = PATTERNS[name]
    if not p or not targetActor or not targetActor:IsValid() then return false end
    if asc:TryActivate(p.tag, targetActor) then
        Record(name)
        brain.chain = chained and (brain.chain + 1) or 0
        Core.Log(string.format("pattern %s%s (dist %.1f angle %.0f dodge %.2f aggr %.2f)", name, chained and " [chain]" or "",
            brain.read.dist, brain.read.angle, brain.read.dodge, Aggression()))
        return true
    end
    return false
end

-- 이어 치기 후보: { 패턴, 조건(r), 가중치, 2페이즈만, 쿨다운 무시 }
local function Behind(r) return r.angle > cfg.behindAngle end
local function Hugging(r) return r.dist < cfg.hugDistance + 0.3 end
local FOLLOW_UPS = {
    combo = {
        { "slam", function(r) return r.dist > 3.2 end, 1.0 },     -- 물러나면 뛰어든다
        { "spin", Behind, 1.2 },
        { "stomp", Hugging, 1.0 },
        { "double", function(r) return r.angle < 40 end, 0.5 },
    },
    jab = {
        { "sweep", function(r) return r.angle > 35 end, 1.2 },     -- 옆으로 피하면 휘두른다
        { "stomp", Hugging, 1.0 },
        { "combo", function(r) return r.angle <= 35 end, 0.8 },
        { "double", function(r) return r.angle <= 35 end, 0.6 },
    },
    sweep = {
        { "spin", Behind, 1.0, true },
        { "stomp", Hugging, 0.8 },
        { "pound", function(r) return r.dist > 6.0 end, 0.8, true },
    },
    stomp = {
        { "slam", function(r) return r.dist > 3.0 end, 1.0 },     -- 밀려난 대상에게 뛰어든다
        { "spin", function(r) return r.dist < 3.5 end, 0.6, true },
    },
    slam = {
        { "stomp", function(r) return r.dist < 2.6 end, 1.0 },    -- 착지를 노리고 붙은 대상
        { "sweep", function(r) return r.angle > 70 end, 0.8 },
        { "slam", function(r) return r.dist > 5.0 end, 1.0, true, true }, -- 2페이즈: 도망치면 한 번 더 뛴다
    },
    leap = {
        { "stomp", function(r) return r.dist < 2.6 end, 1.0 },
        { "combo", function(r) return r.angle < 40 end, 0.8, true },
        { "pound", function(r) return r.dist > 7.0 end, 0.6, true },
    },
    spin = {
        { "pound", function(r) return r.dist > 6.0 end, 0.8, true },
        { "slam", function(r) return r.dist > 4.0 end, 0.6, true },
    },
    pound = {
        { "leap", nil, 1.0, true },
        { "slam", nil, 0.8, true },
    },
    double = {
        { "spin", function(r) return Behind(r) or Hugging(r) end, 1.0, true },
        { "stomp", Hugging, 0.8 },
    },
}
local FOLLOW_UP_CHANCE = {
    combo = 0.3, jab = 0.45, sweep = 0.25, stomp = 0.35, slam = 0.3, leap = 0.3, spin = 0.2, pound = 0.35, double = 0.25,
}

PickFollowUp = function(from, targetActor)
    if not targetActor or not targetActor:IsValid() or Core.IsDead() then return nil end
    if brain.groggyPending or asc:HasTag("State.Groggy") then return nil end
    local phase2 = IsPhase2()
    local maxChain = phase2 and cfg.maxChainPhase2 or cfg.maxChain
    if brain.chain >= maxChain then return nil end
    local chance = (FOLLOW_UP_CHANCE[from] or 0.3) + Aggression() * 0.35 + (phase2 and 0.15 or 0.0)
    if math.random() >= chance then return nil end

    local r = brain.read
    local options, total = {}, 0.0
    for _, option in ipairs(FOLLOW_UPS[from] or {}) do
        local name, condition, weight, phase2Only, ignoreCooldown = option[1], option[2], option[3], option[4], option[5]
        if (not phase2Only or phase2) and Available(name, ignoreCooldown) and (not condition or condition(r)) then
            options[#options + 1] = { name = name, weight = weight, ignoreCooldown = ignoreCooldown }
            total = total + weight
        end
    end
    if total <= 0.0 then return nil end
    local roll = math.random() * total
    for _, option in ipairs(options) do
        roll = roll - option.weight
        if roll <= 0.0 then
            if option.ignoreCooldown and PATTERNS[option.name].cooldown then
                asc:RemoveEffectsWithTags({ PATTERNS[option.name].cooldown })
            end
            return option.name
        end
    end
    return nil
end

local function ChoosePattern(targetActor)
    if asc:HasTag("Cooldown.Boss.Pattern") then return false end
    local weights = Weights()
    local total = 0.0
    for _, w in pairs(weights) do total = total + w end
    if total <= 0.0 then return false end

    local roll = math.random() * total
    for _, name in ipairs(PATTERN_ORDER) do -- pairs 순서가 매번 달라도 같은 roll이면 같은 결과
        local w = weights[name]
        if w then
            roll = roll - w
            if roll <= 0.0 then return StartPattern(name, targetActor, false) end
        end
    end
    return false
end

-- 패턴 사이 간보기: 대상을 바라본 채 옆걸음. 대상이 옆으로 가는 쪽으로 따라 돌아 앞을 막고, 멀면 다가가며 돈다
local function Stalk(targetActor, dt)
    local r = brain.read
    brain.stalkTime = brain.stalkTime - dt
    if r.dist <= cfg.stalkPunishRange and not asc:HasTag("Cooldown.Boss.Pattern") then
        local pick
        if r.angle > cfg.frontAngle or r.hugTime > 0.5 then
            pick = Available("stomp") and "stomp" or "sweep"
        else
            pick = math.random() < 0.5 and "jab" or "combo"
        end
        if StartPattern(pick, targetActor, false) then
            brain.stalkTime = 0.0
            return
        end
    end
    -- 뒤로 돌아가거나 멀리 빠지면 간보기를 그만두고 바로 대응한다
    if r.angle > cfg.behindAngle or r.dist > cfg.kiteDistance then
        brain.stalkTime = 0.0
        return
    end
    Core.FaceLocation(targetActor.Location)
    local toTarget = Core.DirectionTo(targetActor.Location)
    local side = FVector(-toTarget.y, toTarget.x, 0.0)
    local lateral = r.vel:Dot(side)
    if math.abs(lateral) > 1.0 then brain.stalkSide = lateral > 0.0 and 1 or -1 end
    local move = side * brain.stalkSide
    if r.dist > cfg.stalkKeepDistance then move = move + toTarget * 0.7 end
    if not Core.StrafeTo(move, dt, cfg.stalkSpeedScale) then
        brain.stalkSide = -brain.stalkSide
    end
end

-- 고를 패턴이 없을 때: 멀면 다가가고(아주 멀면 뛰어서), 가까운데 옆·뒤에 있으면 제자리에서 돈다
local function Approach(targetActor)
    local r = brain.read
    if r.dist > cfg.comboRange * 0.75 then
        local charging = asc:HasTag("Boss.Charging")
        SetCharging(r.dist > cfg.chargeDistance or (charging and r.dist > cfg.chargeStop))
        Core.MoveToward(targetActor.Location)
    else
        SetCharging(false)
        Core.Stop()
        Core.FaceLocation(targetActor.Location)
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
            if started then
                AddGroggy(amount)
                brain.read.burst = brain.read.burst + amount
            end
            if not IsPhase2() and Core.GetHealthRatio() <= cfg.phase2Ratio then
                asc:TryActivate("Ability.Boss.PhaseShift") -- 기절 중이면 막히고, 일어난 뒤 UpdateGroggy가 다시 시도한다
            end
        end,
        onStagger = function() StopMontage(0.1) end,
        onDeath = OnBossDeath,
    })
    asc = Core.GetAbilitySystem()
    for _, def in ipairs({ Intro, PhaseShift, Combo, Jab, Sweep, Stomp, Slam, Leap, Spin, Pound, DoublePound, Groggy }) do
        asc:GiveAbility(def)
    end
    started = false
    brain = { last = nil, prev = nil, lightStreak = 0, heavyStreak = 0, chain = 0, stalkTime = 0.0, stalkSide = 1,
        read = NewRead(),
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
    UpdateRead(Core.GetTarget(), dt)
    if Core.IsBusy() then return end

    local targetActor = Core.UpdateTarget(dt)
    if not targetActor then
        SetCharging(false)
        Core.Stop()
        return
    end
    if brain.stalkTime > 0.0 then
        Stalk(targetActor, dt)
        return
    end
    if ChoosePattern(targetActor) then return end
    Approach(targetActor)
end

Core.InstallMessages()
