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
--   강  도약 강타   GolemLeapSmash   대상이 갈 곳을 향해 높이 뛰어올라(메시를 띄운다, 공중에서 몽타주를 느리게) 찍는다 (1.40초)
--   강  돌진 강타   GolemDashStrike  망치를 뒤로 감으며 대상에게 돌진해 그대로 넓게 휘두른다 (Attack1, 0.97초). 2페이즈는 한 번 더 돌진
--   강  회전 후려치기 GolemSpin       망치를 뒤로 감았다가 한 바퀴 돌며 휘두른다 (0.60~1.10초, 망치가 지나가는 각도로 판정)
--   강  지면 충격파 GolemPound       제자리에서 찍어 대상 쪽으로 바닥을 타고 가는 충격파 3줄(2페이즈 5줄)을 보낸다 (1.02초)
--   강  2연속 내려찍기 GolemDoublePound 앞 오른쪽을 한 번 찍고, 다시 겨눠 정면을 크게 한 번 더 (0.72 / 1.52초)
--   강  대공 잡기 GolemAirGrab: 몽타주를 airGrabSpeed배로 빠르게 돌린다. 예고·도약 내내 대상의 3D 속도로 잡는 순간 위치를
--       내다보며 따라가고(airGrabLead), 손 판정은 airGrabCatch 앞뒤 창(airGrabCatchWindow) 동안 계속 본다.
--       그냥 움직이기만 하면 잡힌다. 잡기 직전 급격히 방향을 꺾거나 내려와야 피한다. 헛잡으면 긴 빈틈.
--   강  EMP GolemEmpRoar: 전용 EmpRoar 몽타주 1.25초에 메카 EN 소진·2.5초 부스트 봉쇄. IsRaging과 별개.
--   특  검기 배리어 GolemShieldChannel: 전용 시작/버티기/완성 클립 + ShieldBreak. 검기만 별도 ASC에 피해.
--       보이는 모양은 보스 메시를 그대로 감싸는 보라색 막 (ConfigureBossShieldShell). 판정은 몸 전체(형태 무관).
--   2페이즈 천장: 아레나 바닥 + ceilingHeight부터 주기 감전 (전깃줄·전기 아크는 ABossShieldDome 천장 모드, 감전 순간 낙뢰).
--       비행 누적 시간/높이에 최우선 대공 대응.
--   GAS 추가: Ability.Golem.Heavy.AirGrab / .EmpRoar, Ability.Golem.ShieldChannel,
--     Boss.ShieldChannel + State.Invulnerable(배리어), State.MechaEmpDisabled(GE_GolemEmpDisruption).
--
-- 두뇌 (단조롭지 않게, 플레이어를 읽고 대응한다):
--   대상 읽기   속도(내다보기), 평균 거리(멀리서 쏘는지), 뒤·옆에 붙은 시간, 바짝 붙은 시간, 다가오는/멀어지는 속도,
--               강공격을 피한 비율(dodge), 최근에 받은 피해(burst), 마지막으로 맞힌 뒤 지난 시간, 대상 체력
--   패턴 고르기 거리·각도로 쓸 수 있는 패턴만 남기고, 위 상황으로 가중치를 곱한 뒤 랜덤:
--               뒤·옆 → 휘두르기·회전 / 바짝 붙음 → 발 구르기 / 멀리서 쏨 → 돌진·지면 충격파·도약·점프 / 다가옴 → 빠른 2연타·휘두르기
--               피하기를 잘하면 → 2연속 내려찍기(다시 겨눈다)와 내다보기가 정확해진다 / 몰아치면 → 회전·발 구르기로 떼어낸다
--               약공격 3번 뒤에는 강공격만, 강공격 2번 뒤에는 약공격 쪽으로, 같은 패턴·ABAB 반복은 확률이 준다
--   이어 치기   패턴 끝 무렵 상황을 다시 보고 다음 패턴으로 바로 잇는다 (FOLLOW_UPS). 1페이즈 1번, 2페이즈 2번까지
--               예: 콤보 → 물러나면 점프 내려찍기, 뒤로 돌면 회전 / 점프 착지 → 다가오면 발 구르기 / 2페이즈 점프 → 또 점프
--   공격성      오래 못 맞히거나, 몰아쳐 맞거나, 대상 체력이 낮으면 오른다. 패턴 간격·간보기·이어 치기·강공격 비중이 따라 변한다
--   간보기      패턴 사이에 가끔 옆걸음으로 돈다. 대상이 옆으로 가는 쪽으로 따라 돌며 앞을 막고, 멀면 다가가고, 붙으면 바로 친다
--   추격        멀리 있으면 뛰어서(MoveSpeed 버프) 다가간다. 정면 패턴은 대상이 앞쪽 frontAngle 안에 있어야 쓴다 (아니면 돌아선다)
--
-- 크기: 판정 거리·반경·사거리는 메시 배율 0.021(쇼케이스·스포너 기준) 값이다. 씬의 메시가 더 크면(보스방 0.05)
--   Reset이 SCALED_KEYS / SCALED_HITS를 그 배율만큼 늘린다 (망치가 닿아 보이는 곳까지 맞는다).
-- 휘두르기: 약공격 판정마다 짧게 앞으로 내딛고(lunge), 망치가 지나간 호를 따라 바닥 자국·파티클(SwingTrail)을 남긴다.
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
--                                         GolemDoublePound(.DoublePound) GolemDashStrike(.Dash) — 각자 쿨다운 Cooldown.<이름>
--                                         GolemAirGrab(.AirGrab) GolemEmpRoar(.EmpRoar) — 비행 대응 최우선
--               특 GolemShieldChannel (Ability.Golem.ShieldChannel, Boss.ShieldChannel + State.Invulnerable)
--               돔 Enemy/BossShield.lua의 별도 ASC: 검기만 Combat.ApplyDamage로 Health를 깎는다
--               GolemGroggy      (Ability.Boss.Groggy, State.Groggy + State.SuperArmor 동안 다른 패턴 금지)
--   이펙트      GE_GolemPhase2 (무한): Boss.Phase2, MoveSpeed ×1.2, AnimRate ×1.15, CooldownScale ×0.7
--               GE_GolemPatternCooldown: 패턴 사이 간격 (Cooldown.Boss.Pattern)
--               GE_GolemCharge (무한, 켜고 끈다): Boss.Charging, MoveSpeed ×chargeSpeedScale (멀리서 뛰어 다가갈 때)
--               GE_GolemEmpDisruption (2.5초): 메카 State.MechaEmpDisabled, MechaGAS가 C++ EN/부스트 동기화
-- 새 도구 Tools/EnemyTest/anim_retarget/make_golem_attacks.py: airgrab / emproar / shieldchannel / shieldbreak.
-- 과거 제작 도구가 없는 체크아웃에서 복원했다. 기존 공격 클립 바이너리는 변경하지 않는다.

local Attributes = require("GAS/Attributes")
local Effect = require("GAS/Effect")
local Ability = require("GAS/Ability")
local AbilitySystem = require("GAS/AbilitySystem")
local Combat = require("GAS/Combat")
local Core = require("Enemy/EnemyCore")
-- 보스전 무전은 시작(boss_intro)과 사망 때만 나온다 (Story/RadioDirector.lua). 여기서는 보내지 않는다
Core.ALLOW_SHAKE = true -- 일반 몹은 화면을 흔들지 않는다. 보스는 흔든다

local atan2 = math.atan2 or math.atan

local CONFIG = {
    meshName = "SkeletalMeshComponent",
    referenceMeshScale = 0.021, -- 아래 거리 값이 맞춰진 메시 배율. 씬 메시가 크면 그 비율만큼 늘린다
    capsuleScaleMax = 1.8,      -- 몸집이 커지면 캡슐(충돌·피격)도 이 배율까지 같이 키운다 (더 크면 길목에 걸린다)
    maxHealth = 180,
    mechaDamageTaken = 1.0,     -- 메카 피해 배율 (잡몹 기본 4에서 보스는 그대로)
    walkSpeed = 260.0,
    turnRate = 220.0,
    detectionRadius = 30.0,
    loseRadius = 80.0,
    ignoreAlerts = true,
    noticeWhenSeen = false,     -- 화면에 보였다고 등장 연출이 먼저 시작되지 않게 한다 (EnemyCore)
    countKill = false,
    healthKey = "BossHealth",
    poise = 5,
    hitStun = 0.35,
    knockback = 0.0,            -- 거대한 몸이 밀려나면 어색하다
    deathLifeSpan = 12.0,
    ragdollOnDeath = false,     -- 래그돌 없이 애님 블루프린트 Death 상태(Death1)로 쓰러진다
    hitShake = 0.12,
    deathShake = 0.9,
    deathHitStop = 0.25,
    -- 맞을 때 연출 (EnemyCore): 돌 파편 + 불꽃, 짧은 히트스톱, 돌 깨지는 소리
    hitParticle = "Particles/EnemyWarriorImpact.particle",
    hitParticleExtra = { "Particles/BulletHitMech.particle", "Particles/HitParticles.particle" },
    hitParticleOffset = 0.6,
    hitHitStop = 0.045,
    hitHitStopCooldown = 0.18,
    hitHitStopBigDamage = 1.5,
    -- 돌 몸통(음정 없는 '톡'+자갈) 두 가지 + 녹슨 철 장갑 '텅' 한 가지에서 무작위
    hitSound = { "Sounds/Enemy/HitStone1.wav", "Sounds/Enemy/HitStone2.wav", "Sounds/Enemy/HitStoneArmor.wav" },
    hitVolume = 0.9,
    hitSoundPitch = { 0.85, 1.05 },
    deathSound = "Sounds/Enemy/DeathGolem.wav",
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
    -- lunge: 판정 직전 lungeTime초 동안 앞으로 내딛는 거리 (m)
    comboHits = {
        { time = 0.30, forward = 1.5, radius = 2.9, halfAngle = 95, damage = 1, lunge = 0.7 },
        { time = 0.93, forward = 1.7, radius = 3.1, halfAngle = 100, damage = 1, lunge = 0.7 },
        { time = 1.57, forward = 2.2, radius = 3.8, halfAngle = 110, damage = 2, lunge = 1.2 },
    },
    lungeTime = 0.22,
    telegraphLead = 0.3,        -- 약공격 판정 이만큼 전에 바닥 예고
    comboTrackFrom = 1.0,       -- 마지막 훅 전에 대상 쪽으로 천천히 돈다
    comboTrackTo = 1.35,
    comboChainAt = 2.35,
    comboRecover = 0.15,

    -- 약공격: 빠른 2연타 (Attack3)
    jabMontage = "Animations/GolemQuickJab.animmontage",
    jabRange = 3.3,
    jabHits = {
        { time = 0.30, forward = 1.5, radius = 2.9, halfAngle = 95, damage = 1, lunge = 0.8 },
        { time = 0.93, forward = 1.7, radius = 3.1, halfAngle = 100, damage = 1, lunge = 0.8 },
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
    sweepHit = { time = 0.97, forward = 1.2, radius = 5.0, halfAngle = 135, damage = 2, lunge = 1.0 },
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
    slamLift = 1.0,             -- 클립의 점프(약 1.6m) 위에 더 띄우는 높이 (메시를 올린다)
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

    -- 강공격: 도약 강타 (Attack4). 클립은 한 걸음 뛰어드는 정도라, 공중 구간(leapAirFrom~leapAirTo)에는
    -- 몽타주를 leapHang배로 느리게 돌리며 메시를 leapHeight m 띄우고, 캡슐은 대상이 갈 곳까지 직접 옮긴다 (루트 모션 대신)
    leapMontage = "Animations/GolemLeapSmash.animmontage",
    leapLength = 2.93,
    leapMin = 3.0,
    leapMax = 9.5,
    leapImpact = 1.40,
    leapAirFrom = 0.62,         -- 발이 땅을 떠나는 몽타주 시각
    leapAirTo = 1.26,           -- 다시 닿는 시각 (타격 직전)
    leapHang = 0.5,             -- 공중 구간 몽타주 속도 배율 (작을수록 오래 떠 있다)
    leapHeight = 2.6,           -- 꼭대기 높이 (m)
    leapPeak = 0.42,            -- 공중 시간 중 꼭대기 위치 (빨리 오르고 무겁게 떨어진다)
    leapTravelMin = 1.5,        -- 공중에서 앞으로 가는 거리 (대상까지 거리로 정한다)
    leapTravelMax = 8.5,
    leapHeadOffset = 1.1,       -- 착지한 몸에서 망치 머리까지 (판정 원 중심)
    leapRight = -0.28,
    leapRadius = 3.4,
    leapDamage = 3,
    leapShake = 1.0,
    leapCooldown = 6.0,
    leapChainAt = 2.1,
    leapRecover = 0.3,
    leapWaveBolts = 12,         -- 2페이즈 착지 충격파
    leapWaveSpeed = 8.0,

    -- 강공격: 돌진 강타 (Attack1). 망치를 뒤로 감는 동안(dashFrom~dashTo) 대상에게 돌진하고 그대로 넓게 휘두른다
    dashMontage = "Animations/GolemSweep.animmontage",
    dashMin = 3.5,
    dashMax = 10.0,
    dashFrom = 0.18,
    dashTo = 0.86,
    dashTurnRate = 70.0,        -- 돌진 중 대상 쪽으로 꺾는 속도 (도/초)
    dashStopShort = 2.2,        -- 대상 앞 이만큼에서 멈춘다
    dashTravelMin = 2.0,
    dashTravelMax = 9.0,
    dashHit = { time = 0.97, forward = 1.3, radius = 5.2, halfAngle = 140, damage = 3 },
    dashBodyRadius = 1.6,       -- 돌진 중 몸에 부딪힌 대상도 맞는다
    dashBodyDamage = 1,
    dashBumpUntil = 0.6,        -- 돌진 진행 비율 이때까지만 박치기
    dashCooldown = 5.0,
    dashChainAt = 1.6,
    dashEnd = 2.3,
    dashRecover = 0.45,         -- 강공격이라 빈틈이 길다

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
    groggyMax = 75,             -- 너무 자주 쓰러져서 42 → 75
    groggyHeavyScale = 1.5,     -- 강공격 중에 맞힌 피해 배율 (빈틈을 노리면 빨리 찬다)
    groggyDecayDelay = 2.5,     -- 이 시간 동안 안 맞으면
    groggyDecayRate = 9.0,      -- 초당 줄어드는 양
    groggyLockout = 14.0,       -- 일어난 뒤 게이지가 쌓이지 않는 시간
    groggyShake = 0.5,

    -- 메카 기절 (초). 강공격에 맞은 메카가 휘청이며 조작이 잠긴다 (Core.StunMecha). 잔타(콤보·잽·쓸기·충격파)는 안 묶는다
    mechaStun = {
        airgrab = 2.6,
        ceiling = 0.35,
        shield = 2.0,
        stomp = 0.8,
        slam = 1.4,
        leap = 1.8,
        dash = 1.2,             -- 돌진 끝 휘두르기 (몸통 박치기는 기절 없음)
        spin = 0.9,
        pound = 1.2,
        double = 1.5,           -- 2연속 내려찍기의 2타 (1타는 기절 없음)
    },

    -- 신규 클립 시각: make_golem_attacks.py의 AIRGRAB_*/EMP_*/SHIELD_*와 함께 조정한다.
    airGrabMontage = "Animations/GolemAirGrab.animmontage",
    airGrabTriggerTime = 2.0, airGrabTriggerHeight = 7.0, airGrabMinHeight = 1.2,
    airGrabTakeoff = 0.60, airGrabCatch = 1.08, airGrabLand = 1.65, airGrabLength = 4.2,
    airGrabSpeed = 1.6,             -- 몽타주 배속 (위 시각은 몽타주 기준). 예고 0.38초, 손이 닿기까지 0.68초
    airGrabLead = 1.0,              -- 잡는 순간까지 남은 시간 x 대상 속도만큼 앞을 노린다
    airGrabMaxLead = 14.0,          -- 내다보는 거리 상한 (m)
    airGrabVelocitySmoothing = 0.08,
    airGrabCatchWindow = { -0.10, 0.16 }, -- airGrabCatch 앞뒤로 손 판정을 계속 보는 구간 (몽타주 초)
    airGrabRange = 23.0, airGrabTravelMax = 26.0, airGrabHeightMax = 24.0,
    airGrabHandHeight = 4.0, airGrabRadius = 2.8, airGrabDamage = 6,
    airGrabLaunchDown = 34.0, airGrabLaunchForward = 0.75,
    airGrabCooldown = 10.0, airGrabRecover = 0.5, airGrabMissRecover = 1.3,
    empMontage = "Animations/GolemEmpRoar.animmontage",
    empRelease = 1.25, empLength = 3.2, empRadius = 28.0, empCooldown = 14.0, empDisable = 2.5,
    ceilingHeight = 13.0, ceilingRadius = 48.0, ceilingInterval = 1.0,
    ceilingDamage = 1.5, ceilingWarnDistance = 2.5, ceilingFxInterval = 0.65,
    shieldMontage = "Animations/GolemShieldChannel.animmontage",
    shieldBreakMontage = "Animations/GolemShieldBreak.animmontage",
    shieldHoldFrom = 1.1, shieldHoldTo = 7.1, shieldExplosionAt = 8.0, shieldLength = 9.4,
    shieldSpeed = 1.3,          -- 배리어 몽타주 배속. 위 시각은 몽타주 기준: 버티기 6초 → 약 4.6초
    shieldBreakLength = 0.9, shieldHealth = 7.5, shieldRadius = 6.0, -- 3단계 검기 1회 또는 2단계 2회
    shieldExplosionRadius = 28.0, shieldDamage = 8, shieldPush = 18.0,
    shieldCooldown = 28.0, shieldPhase2Cooldown = 19.0, shieldThresholds = { 0.75, 0.40 },
    electricFx = "Particles/EnemyDroneCharge.particle",
    sparkFx = "Particles/BulletHitMech.particle",
    impactSound = "Sounds/Enemy/HeavyImpact.wav",
    roarSound = "Sounds/Enemy/BossRoar.wav",            -- EMP·배리어·낚아채기 도약 같은 큰 기술의 시작
    swingFx = "Particles/EnemyWarriorSlash.particle",   -- 휘두른 호를 따라
    smashFx = "Particles/EnemyToiletMechSmash.particle", -- 도약·돌진 착지
    dashFx = "Particles/BoostShockwave.particle",        -- 도약·돌진 출발
    waveFx = "Particles/EnemySpiderSlam.particle",       -- 바닥을 타고 가는 충격파가 지나가는 자리 (데칼 대신)
    waveFxInterval = 0.08,
    swingSound = "Sounds/Enemy/SwingHammer.wav",
    swingSoundLead = 0.4,       -- 바람 소리가 가장 큰 순간(파일 0.4초)이 타격 순간에 오도록 그만큼 먼저 튼다
    impactFx = nil,
    roarFx = nil,
}

-- 메시 배율에 맞춰 늘리는 거리 값 (m)
local SCALED_KEYS = {
    "hugDistance", "kiteDistance", "maxLead", "stalkPunishRange", "stalkKeepDistance",
    "chargeDistance", "chargeStop", "phaseShiftPushRadius",
    "comboRange", "jabRange", "sweepRange", "stompRange", "stompRadius",
    "slamMin", "slamMax", "slamMaxTravel", "slamForward", "slamRight", "slamRadius", "slamLift",
    "leapMin", "leapMax", "leapHeight", "leapTravelMin", "leapTravelMax", "leapHeadOffset", "leapRight", "leapRadius",
    "dashMin", "dashMax", "dashStopShort", "dashTravelMin", "dashTravelMax", "dashBodyRadius",
    "spinRange", "spinRadius",
    "poundMin", "poundMax", "poundForward", "poundRight", "poundRadius", "poundWaveLength", "poundWaveRadius",
    "doubleRange",
    "airGrabHandHeight", "airGrabRadius", "shieldRadius",
}
-- 판정 표 (하나 또는 목록): forward / right / radius / lunge를 늘린다
local SCALED_HITS = { "comboHits", "jabHits", "sweepHit", "dashHit", "doubleHit1", "doubleHit2" }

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
local mesh          -- 도약 때 띄우는 메시 컴포넌트
local meshBase      -- 메시 기본 상대 위치
local capsuleBase   -- 씬에 놓인 캡슐 { radius, halfHeight, meshZ } (처음 한 번 읽는다)
local shieldDome, ceilingVisual
local arenaCenter, ceilingClock, ceilingFxClock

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

local EmpDisruption = Effect.Duration({
    name = "GE_GolemEmpDisruption", duration = { setByCaller = "Duration", default = 2.5 },
    grantedTags = { "State.MechaEmpDisabled" }, applicationBlocked = { "State.Dead", "State.Invulnerable" },
    stackLimit = 1,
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

-- 메시를 h m 띄운다 (캡슐은 바닥에 그대로, 공중에 뜬 것처럼 보이기만 한다)
local function SetLift(h)
    if not mesh or not meshBase then return end
    pcall(function() mesh.Location = meshBase + FVector(0.0, 0.0, h) end)
end

-- 빨리 오르고 무겁게 떨어지는 포물선 (u 0~1, 꼭대기는 peak)
local function LiftCurve(u, peak)
    if u <= 0.0 or u >= 1.0 then return 0.0 end
    local x = u < peak and (u / peak) or (1.0 - (u - peak) / (1.0 - peak))
    return u < peak and (1.0 - (1.0 - x) * (1.0 - x)) or (1.0 - (1.0 - x) * (1.0 - x)) * x ^ 0.35
end

local function SetMontageRate(rate)
    pcall(function()
        local graph = obj:GetAnimGraph()
        if graph then graph:SetMontagePlayRate(rate) end
    end)
end

local function SetVelocity(v)
    pcall(function() obj:OverrideGroundVelocity(v) end)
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

-- 원 판정 + 소리·흔들림 (공격 자리에 바닥 데칼은 띄우지 않는다). 맞힌 대상이 있으면 true
local function Impact(center, radius, damage, shake, stun)
    local hits = Core.DamageInRadius(center, radius, cfg.targetTag, damage, obj)
    for _, actor in ipairs(hits) do Core.StunMecha(actor, stun) end
    Core.PlaySound(cfg.impactSound, center, 1.0, 0.9)
    Core.ActivateFx(cfg.impactFx)
    Core.Shake(shake)
    Core.HitStop(0.07)
    if #hits > 0 then Landed() end
    return #hits > 0
end

-- 앞쪽 부채꼴(반지름 radius, 반각 halfAngle도) 안의 대상에게 피해. 부채꼴 원점은 몸 중심
local function SweepHit(hit, stun)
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
                Core.StunMecha(actor, stun)
                Core.Shake(0.15 * hit.damage)
                landed = true
            end
        end
    end
    if landed then Landed() end
    return landed
end

-- 망치가 지나간 호를 따라 파티클을 남긴다 (오른쪽 → 왼쪽으로 차례로). 바닥 데칼은 띄우지 않는다
-- 휘두르는 바람 소리: 타격(At(hitTime))보다 swingSoundLead초 먼저 튼다
local function ScheduleSwingSound(self, hitTime)
    self:Delay(math.max(0.0, At(hitTime) - cfg.swingSoundLead), function()
        Core.PlaySound(cfg.swingSound, obj.Location, 0.9, 0.9 + 0.2 * math.random())
    end)
end

local function SwingTrail(hit)
    local reach = hit.forward + hit.radius * 0.6
    local half = math.rad(math.min(170.0, hit.halfAngle))
    local yaw = math.rad(obj.Rotation.yaw)
    local count = 9
    for i = 0, count - 1 do
        local a = yaw + half - 2.0 * half * i / (count - 1)
        local point = obj.Location + FVector(math.cos(a), math.sin(a), 0.0) * reach
        if i % 2 == 0 then
            Core.SpawnFx(cfg.swingFx, Core.GroundAt(point) + FVector(0.0, 0.0, 1.0),
                FVector(-math.sin(a), math.cos(a), 0.0) * -1.0, 1.0)
        end
    end
    Core.Shake(0.08 + 0.05 * hit.damage)
end

-- 판정 직전 앞으로 내딛기: self.data.lunges에 넣어 두면 ApplyLunges(OnTick)가 캡슐을 민다
local function AddLunge(self, hit)
    if not hit.lunge or hit.lunge <= 0.0 then return end
    self.data.lunges = self.data.lunges or {}
    local from = At(math.max(0.0, hit.time - cfg.lungeTime))
    local to = At(hit.time)
    table.insert(self.data.lunges, { from = from, to = to, speed = hit.lunge / math.max(0.05, to - from) })
end

local function ApplyLunges(self)
    if not self.data.lunges then return end
    -- 이미 바짝 붙었으면 밀고 들어가지 않는다
    if brain.read.dist < cfg.hugDistance then return end
    local t = self.elapsed
    for _, l in ipairs(self.data.lunges) do
        if t >= l.from and t < l.to then
            SetVelocity(Forward() * l.speed)
            return
        end
    end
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
            decal = false, burst = cfg.waveFx, burstInterval = cfg.waveFxInterval, -- 바닥 데칼 대신 흙먼지가 지나간다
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
    -- 밀쳐내는 범위는 데칼 대신 충격파 파티클로 보인다
    Core.SpawnFx(cfg.dashFx, Core.GroundAt(obj.Location) + FVector(0, 0, 0.3), nil, 2.0)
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
local function ChainAt(self, from, montageTime, timeOf)
    self:Delay((timeOf or At)(montageTime), function()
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
        AddLunge(self, hit)
        ScheduleSwingSound(self, hit.time)
        self:Delay(At(hit.time), function()
            SwingTrail(hit)
            SweepHit(hit)
        end)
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

local function FinishAfter(self, montageTime, recover, blendOut, timeOf)
    self:Delay((timeOf or At)(montageTime), function()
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
        ApplyLunges(self)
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
        ApplyLunges(self)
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
        AddLunge(self, hit)
        ScheduleSwingSound(self, hit.time)
        self:Delay(At(hit.time), function()
            SwingTrail(hit)
            SweepHit(hit)
        end)
        ChainAt(self, "sweep", cfg.sweepChainAt)
        FinishAfter(self, cfg.sweepEnd, cfg.sweepRecover, 0.35)
    end,

    -- 휘두르기 전까지 빠르게 돌아선다 (뒤에 있던 대상도 친다)
    OnTick = function(self, dt)
        TrackTarget(self, 0.0, cfg.sweepTrackTo, cfg.sweepTurnRate, dt)
        ApplyLunges(self)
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
            local hit = Impact(center, cfg.stompRadius, cfg.stompDamage, cfg.stompShake, cfg.mechaStun.stomp)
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
            NoteDodge(wasInside, Impact(center, cfg.slamRadius, cfg.slamDamage, cfg.slamShake, cfg.mechaStun.slam))
            if IsPhase2() then RingWave(center, cfg.slamWaveBolts, cfg.slamWaveSpeed, cfg.slamRadius * 0.6) end
        end)
        self:Delay(At(cfg.slamLand), function() Core.Stop() end)
        ChainAt(self, "slam", cfg.slamChainAt)
        FinishAfter(self, cfg.slamLength, cfg.slamRecover)
    end,

    -- 공중에 있는 동안 캡슐을 착지 지점 쪽으로 옮긴다 (벽·캐릭터는 이동 쓸기로 막힌다)
    OnTick = function(self)
        local time = self.elapsed * Rate()
        if time >= cfg.slamTakeoff and time < cfg.slamLand then
            if self.data.speed > 0.0 then SetVelocity(self.data.direction * self.data.speed) end
            SetLift(cfg.slamLift * LiftCurve((time - cfg.slamTakeoff) / (cfg.slamLand - cfg.slamTakeoff), 0.45))
            self.data.lifted = true
        elseif self.data.lifted then
            self.data.lifted = false
            SetLift(0.0)
        end
    end,

    OnEnd = function(self, cancelled)
        SetLift(0.0)
        if cancelled and self.data.struck then
            StopMontage(0.15)
            Core.Stop()
            return
        end
        OnInterrupted(self, cancelled, 0.4)
    end,
})

-- ---------- 어빌리티: 강공격 도약 강타 ----------
-- 공중 구간에는 몽타주를 느리게 돌리고 메시를 높이 띄운다. 캡슐은 속도 덮어쓰기로 착지 지점까지 간다 (루트 모션은 버려진다).

-- 도약 몽타주 시각 → 실제 초 (공중 구간은 leapHang배 느리다)
local function LeapAt(montageTime)
    local slow = math.max(0.0, math.min(montageTime, cfg.leapAirTo) - cfg.leapAirFrom)
    return (montageTime + slow * (1.0 / cfg.leapHang - 1.0)) / Rate()
end

local Leap = Ability.Define({
    name = "GolemLeapSmash",
    tags = { "Ability.Golem.Heavy.Leap" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking", "State.SuperArmor" },
    cancelOnTags = { "State.Dead" },
    cooldown = function() return cfg.leapCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        local impact = LeapAt(cfg.leapImpact)
        local aim = Predict(targetActor, impact * 0.8)
        Core.FaceLocation(aim, true)
        PlayMontage(cfg.leapMontage)
        local distance = Core.Horizontal(aim - obj.Location):Length()
        local travel = Clamp(distance - cfg.leapHeadOffset, cfg.leapTravelMin, cfg.leapTravelMax)
        self.data.airFrom = LeapAt(cfg.leapAirFrom)
        self.data.airTo = LeapAt(cfg.leapAirTo)
        self.data.direction = Forward()
        self.data.speed = travel / math.max(0.1, self.data.airTo - self.data.airFrom)
        local center = LocalPoint(travel + cfg.leapHeadOffset, cfg.leapRight)
        Core.ShowTelegraph(center, cfg.leapRadius, impact)
        local wasInside = InsideCircle(targetActor, center, cfg.leapRadius + 1.0)

        self:Delay(self.data.airFrom, function()
            SetMontageRate(Rate() * cfg.leapHang)
            Core.SpawnFx(cfg.dashFx, Core.GroundAt(obj.Location) + FVector(0.0, 0.0, 0.3), nil, 1.5)
            Core.Shake(0.3)
        end)
        self:Delay(self.data.airTo, function()
            SetMontageRate(Rate())
            SetLift(0.0)
            Core.Stop()
        end)
        self:Delay(impact, function()
            NoteDodge(wasInside, Impact(center, cfg.leapRadius, cfg.leapDamage, cfg.leapShake, cfg.mechaStun.leap))
            Core.SpawnFx(cfg.smashFx, Core.GroundAt(center) + FVector(0.0, 0.0, 0.3), nil, 2.0)
            Core.SpawnFx(cfg.dashFx, Core.GroundAt(center) + FVector(0.0, 0.0, 0.3), nil, 1.5)
            if IsPhase2() then RingWave(center, cfg.leapWaveBolts, cfg.leapWaveSpeed, cfg.leapRadius * 0.6) end
        end)
        ChainAt(self, "leap", cfg.leapChainAt, LeapAt)
        FinishAfter(self, cfg.leapLength, cfg.leapRecover, nil, LeapAt)
    end,

    OnTick = function(self)
        local t = self.elapsed
        if t >= self.data.airFrom and t < self.data.airTo then
            SetVelocity(self.data.direction * self.data.speed)
            SetLift(cfg.leapHeight * LiftCurve((t - self.data.airFrom) / (self.data.airTo - self.data.airFrom), cfg.leapPeak))
        end
    end,

    OnEnd = function(self, cancelled)
        SetLift(0.0)
        if cancelled then StopMontage(0.2) end
    end,
})

-- ---------- 어빌리티: 강공격 돌진 강타 ----------
-- 망치를 뒤로 감는 동안 대상에게 돌진한다 (빠르게 출발해 휘두르기 직전에 멈춘다). 돌진 중 부딪히면 몸통 박치기 피해.

local DashStrike = Ability.Define({
    name = "GolemDashStrike",
    tags = { "Ability.Golem.Heavy.Dash" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking", "State.SuperArmor" },
    cancelOnTags = { "State.Dead" },
    cooldown = function() return cfg.dashCooldown * asc:Get("CooldownScale", 1) end,

    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        local from, to = At(cfg.dashFrom), At(cfg.dashTo)
        local aim = Predict(targetActor, to)
        Core.FaceLocation(aim, true)
        PlayMontage(cfg.dashMontage)
        local distance = Core.Horizontal(aim - obj.Location):Length()
        local travel = Clamp(distance - cfg.dashStopShort, cfg.dashTravelMin, cfg.dashTravelMax)
        self.data.from, self.data.to = from, to
        -- 속도 = sin 모양 (출발·멈춤이 부드럽다): 면적이 travel이 되도록 꼭대기 = travel·π / (2·시간)
        self.data.peak = travel * math.pi / (2.0 * math.max(0.1, to - from))
        self.data.bumped = {}
        local hit = cfg.dashHit
        Core.ShowLineTelegraph(obj.Location, Forward(), travel + hit.forward, cfg.dashBodyRadius * 1.6, from + At(0.2),
            Core.COLOR_DANGER)
        self:Delay(from, function()
            Core.SpawnFx(cfg.dashFx, Core.GroundAt(obj.Location) + FVector(0.0, 0.0, 0.3), nil, 1.5)
            Core.Shake(0.25)
        end)
        self:Delay(At(hit.time - cfg.telegraphLead - 0.1), function()
            Core.ShowTelegraph(LocalPoint(hit.forward, 0.0), hit.radius * 0.8, At(cfg.telegraphLead + 0.1), Core.COLOR_DANGER)
        end)
        ScheduleSwingSound(self, hit.time)
        self:Delay(At(hit.time), function()
            SwingTrail(hit)
            local landed = SweepHit(hit, cfg.mechaStun.dash)
            Core.SpawnFx(cfg.smashFx, Core.GroundAt(LocalPoint(hit.forward + hit.radius * 0.4, 0.0)) + FVector(0, 0, 0.3), nil, 2.0)
            Core.Shake(0.4)
            Core.HitStop(0.06)
            self.data.struck = landed
        end)
        ChainAt(self, "dash", cfg.dashChainAt)
        FinishAfter(self, cfg.dashEnd, cfg.dashRecover, 0.35)
    end,

    OnTick = function(self, dt)
        local t = self.elapsed
        if t < self.data.from or t >= self.data.to then return end
        local u = (t - self.data.from) / (self.data.to - self.data.from)
        local target = self.data.target
        if target and target:IsValid() then TurnToward(target.Location, cfg.dashTurnRate, dt) end
        SetVelocity(Forward() * (self.data.peak * math.sin(math.pi * u)))
        -- 빠르게 달리는 동안 몸에 닿은 대상은 한 번 박치기 (멈추는 끝에서는 안 친다: 맞은 뒤 무적이 휘두르기를 먹지 않게)
        if u > cfg.dashBumpUntil then return end
        for _, actor in ipairs(Core.FindInCylinder(obj.Location + Forward() * cfg.dashBodyRadius * 0.5,
            cfg.dashBodyRadius, cfg.targetTag)) do
            if actor:IsValid() and not self.data.bumped[actor.UUID] then
                self.data.bumped[actor.UUID] = true
                if Combat.ApplyDamage(obj, actor, cfg.dashBodyDamage, Forward()) then Core.Shake(0.3) end
            end
        end
    end,

    OnEnd = function(self, cancelled)
        if cancelled then
            StopMontage(0.2)
            Core.Stop()
        end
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
                local close = Core.Horizontal(actor.Location - obj.Location):Length() < 1.2 * cfg.bodyScale + Core.BodyExtra(actor)
                if close or SweptPast(prev, current, AngleTo(actor.Location)) then
                    self.data.hit[key] = true
                    local away = Core.Horizontal(actor.Location - obj.Location):Normalize()
                    if Combat.ApplyDamage(obj, actor, cfg.spinDamage, away) then
                        Core.StunMecha(actor, cfg.mechaStun.spin)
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
            Impact(center, cfg.poundRadius, cfg.poundDamage, cfg.poundShake, cfg.mechaStun.pound)
            for _, direction in ipairs(self.data.directions or { Forward() }) do
                Core.FireGroundProjectile({
                    from = center + direction * 1.0,
                    direction = direction,
                    speed = cfg.poundWaveSpeed,
                    radius = cfg.poundWaveRadius,
                    damage = cfg.poundWaveDamage,
                    lifetime = cfg.poundWaveLength / cfg.poundWaveSpeed,
                    color = Core.COLOR_DANGER,
                    decal = false, burst = cfg.waveFx, burstInterval = cfg.waveFxInterval, -- 바닥 데칼 대신 흙먼지가 지나간다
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
            NoteDodge(self.data.wasInside, Impact(center2, h2.radius, h2.damage, cfg.doubleShake, cfg.mechaStun.double))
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

-- ---------- 새 몽타주 패턴: 대공 / EMP / 검기 배리어 ----------
local function MechaAsc(actor)
    if not actor or not actor:IsValid() then return nil end
    local targetAsc = AbilitySystem.Find(actor)
    if targetAsc and targetAsc.mechaStaggerable and not targetAsc:HasTag("State.Dead") then return targetAsc end
end

local function AirHeight(actor)
    if not MechaAsc(actor) then return 0 end
    local hit = RaycastGround(actor.Location + FVector(0, 0, 0.5), FVector(0, 0, -1), 160)
    local ground = hit and hit.Position or arenaCenter
    return math.max(0, actor.Location.z - actor:GetCapsuleHalfHeight() - ground.z)
end

local function DestroyShield()
    if shieldDome and shieldDome:IsValid() then shieldDome:Destroy() end
    shieldDome = nil
    SetGameValue("BossShield", 0)
end

local function ClearFlightVisuals()
    DestroyShield()
    if ceilingVisual and ceilingVisual:IsValid() then ceilingVisual:Destroy() end
    ceilingVisual = nil
    SetGameValue("BossCeilingWarning", 0)
    SetGameValue("BossCeilingActive", 0)
end

local function GrabRate() return Rate() * cfg.airGrabSpeed end
local function GrabAt(seconds) return seconds / GrabRate() end

-- 대상이 seconds초 뒤 있을 곳 (3D, 공중 기동 포함)
local function GrabAim(data, seconds)
    local target = data.target
    local offset = data.vel * (math.max(0, seconds) * cfg.airGrabLead)
    local length = offset:Length()
    if length > cfg.airGrabMaxLead then offset = offset * (cfg.airGrabMaxLead / length) end
    return target.Location + offset
end

local function GrabTryCatch(self)
    local target = self.data.target
    if not MechaAsc(target) then return end
    local hand = obj:GetSocketWorldPosition(cfg.meshName, "hand_l", FVector(0, 0, 0))
    local extraRadius, extraHeight = Core.BodyExtra(target)
    local delta = target.Location - hand
    local radius = cfg.airGrabRadius + (extraRadius or 0)
    if Core.Horizontal(delta):Length() > radius or math.abs(delta.z) > radius + (extraHeight or 0) then return end
    if not Combat.ApplyDamage(obj, target, cfg.airGrabDamage, FVector(0, 0, -1), hand) then return end
    self.data.hit = true
    if Core.StunMecha(target, cfg.mechaStun.airgrab) then
        -- 보스의 지상 캡슐 밖으로 비스듬히 내리꽂아, 보이지 않는 캡슐 위에 착지하지 않게 한다.
        target:Launch((Forward() * cfg.airGrabLaunchForward + FVector(0, 0, -1)):Normalize(), cfg.airGrabLaunchDown)
    end
    Core.SpawnFx(cfg.sparkFx, hand, nil, 0.8)
    Landed()
end

local AirGrab = Ability.Define({
    name = "GolemAirGrab", tags = { "Ability.Golem.Heavy.AirGrab" },
    activationBlocked = PATTERN_BLOCKED, activationOwnedTags = { "State.Attacking", "State.SuperArmor" },
    cancelOnTags = { "State.Dead" }, cooldown = function() return cfg.airGrabCooldown end,
    OnActivate = function(self, targetActor)
        self.data.target = targetActor
        self.data.origin = obj.Location
        self.data.lastPos = targetActor.Location
        self.data.vel = brain.read.vel
        -- 예고·도약 내내 잡는 순간의 위치를 내다보며 겨눈다 (OnTick). 처음 겨눔은 지금 속도 기준.
        self.data.aim = GrabAim(self.data, GrabAt(cfg.airGrabCatch))
        self.data.height = 1.5
        Core.FaceLocation(self.data.aim, true)
        PlayMontage(cfg.airGrabMontage)
        SetMontageRate(GrabRate())
        Core.SpawnFx(cfg.electricFx, LocalPoint(0, 0) + FVector(0, 0, 2 * cfg.bodyScale), nil, GrabAt(cfg.airGrabTakeoff))
        Core.PlaySound(cfg.roarSound, obj.Location, 0.8, 1.15)
        self:Delay(GrabAt(cfg.airGrabTakeoff), function()
            Core.SpawnFx(cfg.dashFx, Core.GroundAt(obj.Location), nil, 1)
        end)
        self:Delay(GrabAt(cfg.airGrabCatch + cfg.airGrabCatchWindow[2]) + 0.01, function()
            Core.Log("airgrab " .. (self.data.hit and "caught" or "miss"))
        end)
        self:Delay(GrabAt(cfg.airGrabLand), function()
            Core.Stop(); SetLift(0)
            Core.SpawnFx(cfg.smashFx, Core.GroundAt(obj.Location) + Forward() * cfg.airGrabHandHeight * 0.4, nil, 2)
            Core.Shake(self.data.hit and 0.9 or 0.45)
            Core.PlaySound(cfg.impactSound, obj.Location, 1, 0.85)
        end)
        self:Delay(GrabAt(cfg.airGrabLength), function()
            Recover(self.data.hit and cfg.airGrabRecover or cfg.airGrabMissRecover)
            self:End()
        end)
    end,
    OnTick = function(self, dt)
        local t = self.elapsed * GrabRate()
        local data = self.data
        -- 대상 3D 속도 (수직 기동까지 읽는다)
        if data.target and data.target:IsValid() and dt and dt > 0 then
            local pos = data.target.Location
            local v = (pos - data.lastPos) * (1 / dt)
            if v:Length() < 60 then
                data.vel = data.vel + (v - data.vel) * (1 - math.exp(-dt / cfg.airGrabVelocitySmoothing))
            end
            data.lastPos = pos
            if t < cfg.airGrabCatch then
                data.aim = GrabAim(data, (cfg.airGrabCatch - t) / GrabRate())
                data.height = Clamp(data.aim.z - Core.GroundAt(data.origin).z - cfg.airGrabHandHeight, 1.5, cfg.airGrabHeightMax)
                Core.FaceLocation(data.aim, true)
            end
        end
        if not data.hit and t >= cfg.airGrabCatch + cfg.airGrabCatchWindow[1]
            and t <= cfg.airGrabCatch + cfg.airGrabCatchWindow[2] then
            GrabTryCatch(self)
        end
        if t >= cfg.airGrabTakeoff and t < cfg.airGrabLand then
            -- 목표를 향한 캡슐은 바닥에서 이동, 메시만 클립 포물선 + SetLift로 높이를 낸다.
            local u = Clamp((t - cfg.airGrabTakeoff) / (cfg.airGrabCatch - cfg.airGrabTakeoff), 0, 1)
            local reach = Core.Horizontal(data.aim - data.origin)
            if reach:Length() > cfg.airGrabTravelMax then reach = reach * (cfg.airGrabTravelMax / reach:Length()) end
            local want = data.origin + reach * u
            SetVelocity(Core.Horizontal(want - obj.Location) * 18)
            local lift = t <= cfg.airGrabCatch and (1 - (1 - u)^2) or
                math.max(0, 1 - ((t - cfg.airGrabCatch) / (cfg.airGrabLand - cfg.airGrabCatch))^2)
            -- 클립 root 자체의 0.5m 포물선은 높이 예산에서 제외한다.
            SetLift(math.max(0, data.height - 0.5 * cfg.bodyScale) * lift)
        end
    end,
    OnEnd = function(self, cancelled)
        SetLift(0); Core.Stop()
        if cancelled then StopMontage(0.15) end
    end,
})

local EmpRoar = Ability.Define({
    name = "GolemEmpRoar", tags = { "Ability.Golem.Heavy.EmpRoar" },
    activationBlocked = PATTERN_BLOCKED, activationOwnedTags = { "State.Attacking", "State.SuperArmor" },
    cancelOnTags = { "State.Dead" }, cooldown = function() return cfg.empCooldown end,
    OnActivate = function(self, targetActor)
        self.data.target = targetActor; self.data.spark = 0
        PlayMontage(cfg.empMontage)
        Core.PlaySound(cfg.roarSound, obj.Location, 0.9, 1.0)
        self:Delay(At(cfg.empRelease), function()
            obj:DisruptMechaBarriersInRadius(obj.Location, cfg.empRadius)
            for _, actor in ipairs(FindActorsInRadius(obj.Location, cfg.empRadius + 3, cfg.targetTag)) do
                local targetAsc = MechaAsc(actor)
                if targetAsc and (actor.Location - obj.Location):Length() <= cfg.empRadius + actor:GetCapsuleRadius() then
                    if targetAsc:ApplyEffectToSelf(EmpDisruption, { setByCaller = { Duration = cfg.empDisable } }) then
                        actor:DrainMechaEnergy()
                        Core.SpawnFx(cfg.sparkFx, actor.Location, nil, 1)
                        Core.Log("EMP drained " .. actor.Name)
                    end
                end
            end
            Core.SpawnFx(cfg.dashFx, obj.Location + FVector(0, 0, 3 * cfg.bodyScale), nil, 2)
            Core.Shake(0.7); Core.PlaySound(cfg.impactSound, obj.Location, 1, 0.75)
        end)
        ChainAt(self, "emp", cfg.empLength - 0.25)
        FinishAfter(self, cfg.empLength, 0.25)
    end,
    OnTick = function(self, dt)
        if self.elapsed * Rate() > cfg.empRelease then return end
        self.data.spark = self.data.spark - dt
        if self.data.spark <= 0 then
            self.data.spark = 0.13
            local center = obj.Location + FVector(0, 0, 2.5 * cfg.bodyScale)
            Core.SpawnFx(cfg.electricFx, center + Right() * (math.sin(self.elapsed * 28) * cfg.bodyScale), nil, 0.45)
        end
    end,
    OnEnd = function(self, cancelled) if cancelled then StopMontage(0.15) end end,
})

local ShieldChannel = Ability.Define({
    name = "GolemShieldChannel", tags = { "Ability.Golem.ShieldChannel" },
    activationBlocked = PATTERN_BLOCKED,
    activationOwnedTags = { "State.Attacking", "State.SuperArmor", "State.Invulnerable", "Boss.ShieldChannel" },
    cancelOnTags = { "State.Dead" },
    cooldown = function() return IsPhase2() and cfg.shieldPhase2Cooldown or cfg.shieldCooldown end,
    OnActivate = function(self)
        DestroyShield()
        PlayMontage(cfg.shieldMontage)
        -- 고정 배속(shieldSpeed): 2페이즈도 검기를 쏠 실제 시간은 같다 (약 4.6초).
        SetMontageRate(cfg.shieldSpeed)
        self.data.phase = "channel"
        shieldDome = SpawnActor("ABossShieldDome", Core.GroundAt(obj.Location), FRotator(),
            { args = { maxHealth = cfg.shieldHealth } })
        if not shieldDome then self:Cancel(); return end
        self.data.dome = shieldDome
        -- 반구 대신 보스 메시를 그대로 감싸는 보라색 막으로 보인다 (판정은 그대로 몸 전체).
        pcall(function() shieldDome:ConfigureBossShieldShell(obj, cfg.meshName) end)
        SetGameValue("BossShield", 1)
        Core.PlaySound(cfg.roarSound, obj.Location, 0.85, 0.9)
        self:Delay(cfg.shieldHoldFrom / cfg.shieldSpeed, function()
            Core.SpawnFx(cfg.smashFx, Core.GroundAt(obj.Location), nil, 1.2)
        end)
        self:Delay(cfg.shieldHoldTo / cfg.shieldSpeed, function()
            if self.data.phase ~= "channel" then return end
            self.data.phase = "complete"
            DestroyShield() -- 파괴 판정 종료. 대폭발 준비 동작까지 몸 무적을 유지한다.
            Core.Log("shield charged")
        end)
        self:Delay(cfg.shieldExplosionAt / cfg.shieldSpeed, function()
            if self.data.phase ~= "complete" then return end
            local center = Core.GroundAt(obj.Location)
            -- 구형 판정: 비행 중에도 폭발 범위 안이면 맞는다.
            for _, actor in ipairs(FindActorsInRadius(center, cfg.shieldExplosionRadius + 3, cfg.targetTag)) do
                if (actor.Location - center):Length() <= cfg.shieldExplosionRadius + actor:GetCapsuleRadius() then
                    local direction = (actor.Location - center):Normalize()
                    if Combat.ApplyDamage(obj, actor, cfg.shieldDamage, direction, actor.Location) then
                        Core.StunMecha(actor, cfg.mechaStun.shield)
                        actor:Launch((direction + FVector(0, 0, 0.25)):Normalize(), cfg.shieldPush)
                        Landed()
                    end
                end
            end
            Core.SpawnFx("Particles/EnemyRobotExplosion.particle", center, nil, 2)
            Core.SpawnFx(cfg.dashFx, center, nil, 2)
            Core.Shake(1); Core.PlaySound(cfg.impactSound, center, 1, 0.7)
            Core.Log("shield explosion")
        end)
        self:Delay(cfg.shieldLength / cfg.shieldSpeed, function()
            if self.data.phase ~= "broken" then Recover(0.7); self:End() end
        end)
    end,
    OnTick = function(self)
        if self.data.phase ~= "channel" then return end
        local dome = self.data.dome
        local shieldAsc = dome and dome:IsValid() and AbilitySystem.Find(dome)
        if not shieldAsc then self:Cancel(); return end
        local fraction = shieldAsc:Get("Health") / shieldAsc:Get("MaxHealth")
        if fraction <= 0 then
            self.data.phase = "broken"
            DestroyShield()
            SetGameValue("BossShield", 0)
            Core.SpawnFx("Particles/EnemyDroneOrbBurst.particle", obj.Location + FVector(0, 0, 3), nil, 2)
            Core.SpawnFx(cfg.dashFx, Core.GroundAt(obj.Location), nil, 1)
            Core.PlayMontage(cfg.shieldBreakMontage, 1)
            Core.Shake(0.65)
            Core.Log("shield broken")
            self:Delay(cfg.shieldBreakLength, function()
                self:End()
                asc:TryActivate("Ability.Boss.Groggy")
            end)
        else
            dome:UpdateBossShieldDome(cfg.shieldRadius, fraction, math.max(0, cfg.shieldHoldTo / cfg.shieldSpeed - self.elapsed), false)
        end
    end,
    OnEnd = function(self, cancelled)
        DestroyShield()
        if cancelled then StopMontage(0.15) end
    end,
})

-- 고정 아레나 기준. 보스가 도약해도 천장은 움직이지 않는다.
local function UpdateCeiling(dt)
    if not IsPhase2() then return end
    ceilingClock = ceilingClock - dt
    ceilingFxClock = ceilingFxClock - dt
    SetGameValue("BossCeilingActive", 1)
    local z = arenaCenter.z + cfg.ceilingHeight
    if not ceilingVisual or not ceilingVisual:IsValid() then
        ceilingVisual = SpawnActor("ABossShieldDome", arenaCenter + FVector(0, 0, cfg.ceilingHeight), FRotator())
        if ceilingVisual then ceilingVisual:ConfigureBossCeilingField(cfg.ceilingRadius) end
    end
    -- 전깃줄·아크 깜빡임은 ABossShieldDome 천장 모드가 그린다. 여기서는 경고 스파크 주기만 센다.
    if ceilingFxClock <= 0 then ceilingFxClock = cfg.ceilingFxInterval end
    local warn = false
    for _, actor in ipairs(GetActorsWithTag(cfg.targetTag)) do
        if MechaAsc(actor) and Core.Horizontal(actor.Location - arenaCenter):Length() <= cfg.ceilingRadius then
            local top = actor.Location.z + actor:GetCapsuleHalfHeight()
            if top >= z - cfg.ceilingWarnDistance then
                warn = true
                if ceilingFxClock == cfg.ceilingFxInterval then Core.SpawnFx(cfg.sparkFx, actor.Location + FVector(0, 0, 1.5), nil, 0.8) end
            end
            if ceilingClock <= 0 and top >= z then
                if Combat.ApplyDamage(obj, actor, cfg.ceilingDamage, FVector(0, 0, -1), actor.Location) then
                    Core.StunMecha(actor, cfg.mechaStun.ceiling)
                    if ceilingVisual and ceilingVisual:IsValid() then
                        pcall(function() ceilingVisual:StrikeBossCeiling(actor.Location) end)
                    end
                    Core.SpawnFx(cfg.sparkFx, actor.Location + FVector(0, 0, 1.5), nil, 0.8)
                    Core.Log("ceiling shock " .. actor.Name)
                end
            end
        end
    end
    SetGameValue("BossCeilingWarning", warn and 1 or 0)
    if ceilingClock <= 0 then ceilingClock = cfg.ceilingInterval end
end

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
        Core.SpawnFx(cfg.smashFx, Core.GroundAt(obj.Location), nil, 1.5)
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
    airgrab = { tag = "Ability.Golem.Heavy.AirGrab", heavy = true, cooldown = "Cooldown.GolemAirGrab",
        max = function() return cfg.airGrabRange end },
    emp = { tag = "Ability.Golem.Heavy.EmpRoar", heavy = true, cooldown = "Cooldown.GolemEmpRoar",
        max = function() return cfg.empRadius end },
    shield = { tag = "Ability.Golem.ShieldChannel", heavy = true, cooldown = "Cooldown.GolemShieldChannel" },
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
    dash = { tag = "Ability.Golem.Heavy.Dash", heavy = true, cooldown = "Cooldown.GolemDashStrike",
        min = function() return cfg.dashMin end, max = function() return cfg.dashMax end },
}
local PATTERN_ORDER = { "combo", "jab", "sweep", "stomp", "slam", "leap", "spin", "pound", "double", "dash", "emp", "shield" }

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
        emp = (brain.airTime or 0) > 0.5 and 3.5 or 0.12,
        shield = IsPhase2() and 0.9 or 0.12,
        combo = 1.0,
        jab = 0.7,
        sweep = 0.45,
        stomp = 0.2,
        slam = 0.5 + 0.3 * brain.lightStreak,
        leap = 0.7 + math.max(0.0, r.dist - cfg.leapMin) / cfg.leapMin * 0.6,
        spin = 0.25,
        pound = 0.35 + math.max(0.0, r.dist - 6.0) * 0.08,
        double = 0.45,
        dash = 1.0 + math.max(0.0, r.dist - cfg.dashMin) / cfg.dashMin * 0.5,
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
        Scale("pound", 2.2); Scale("leap", 1.5); Scale("slam", 1.3); Scale("dash", 2.0)
    end
    -- 뛰어서 쫓아가던 중이면 그대로 돌진해 친다
    if asc:HasTag("Boss.Charging") then Scale("dash", 2.5); Scale("leap", 1.3) end
    -- 다가오면 빠른 패턴으로 맞받아치고, 물러나면 뛰어든다
    if r.closing > 3.0 and r.dist < 6.0 then
        Scale("jab", 1.6); Scale("sweep", 1.4)
    elseif r.closing < -2.5 then
        Scale("slam", 1.5); Scale("leap", 1.3); Scale("pound", 1.3); Scale("dash", 1.8)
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
    emp = {
        { "airgrab", function() return brain.airHeight > cfg.airGrabMinHeight end, 4.0 },
        { "slam", nil, 2.0 }, { "dash", nil, 1.5 }, { "pound", nil, 1.0 },
    },
    combo = {
        { "slam", function(r) return r.dist > cfg.comboRange * 0.85 end, 1.0 },     -- 물러나면 뛰어든다
        { "dash", function(r) return r.dist > cfg.dashMin end, 1.0 },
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
        { "dash", function(r) return r.dist > cfg.dashMin end, 1.0 },  -- 휘두르기를 피해 물러나면 돌진
        { "spin", Behind, 1.0, true },
        { "stomp", Hugging, 0.8 },
        { "pound", function(r) return r.dist > 6.0 end, 0.8, true },
    },
    stomp = {
        { "slam", function(r) return r.dist > cfg.stompRadius * 0.9 end, 1.0 },     -- 밀려난 대상에게 뛰어든다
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
        { "dash", nil, 1.0, true },
        { "leap", nil, 1.0, true },
        { "slam", nil, 0.8, true },
    },
    double = {
        { "spin", function(r) return Behind(r) or Hugging(r) end, 1.0, true },
        { "stomp", Hugging, 0.8 },
        { "dash", function(r) return r.dist > cfg.dashMin end, 0.8 },
    },
    dash = {
        { "dash", function(r) return r.dist > cfg.dashMin end, 1.0, true, true }, -- 2페이즈: 피하면 한 번 더 돌진
        { "spin", function(r) return Behind(r) or Hugging(r) end, 0.8, true },
        { "stomp", Hugging, 0.8 },
        { "leap", function(r) return r.dist > cfg.leapMin end, 0.6, true },
    },
}
local FOLLOW_UP_CHANCE = {
    combo = 0.3, jab = 0.45, sweep = 0.25, stomp = 0.35, slam = 0.3, leap = 0.3, spin = 0.2, pound = 0.35, double = 0.25,
    dash = 0.3,
}

PickFollowUp = function(from, targetActor)
    if not targetActor or not targetActor:IsValid() or Core.IsDead() then return nil end
    if not Core.IsAlive(targetActor) then return nil end -- 대상이 쓰러졌으면 이어 치지 않는다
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
    local airborne = brain.airHeight > cfg.airGrabMinHeight
    local punish = airborne and (brain.airTime >= cfg.airGrabTriggerTime or brain.airHeight >= cfg.airGrabTriggerHeight)
    if punish then
        if Available("airgrab") and StartPattern("airgrab", targetActor, false) then return true end
        if Available("emp") and StartPattern("emp", targetActor, false) then return true end
    end
    for i, threshold in ipairs(cfg.shieldThresholds) do
        if Core.GetHealthRatio() <= threshold and not brain.shieldUsed[i] and Available("shield") then
            if StartPattern("shield", targetActor, false) then brain.shieldUsed[i] = true; return true end
        end
    end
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
    ClearFlightVisuals()
    StopMontage(0.1)
    SetGameValue("BossStunned", 0)
    SetGameValue("BossGroggy", 0)
    SetGameValue("BossActive", 0)
    SetGameValue("BossDead", 1)
    for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
        actor:SendMessage("OnBossDead", obj)
    end
end

-- 씬 메시 배율 / 기준 배율
local function BodyScale()
    local ok, scale = pcall(function() return obj:GetComponentRelativeScale(CONFIG.meshName) end)
    if ok and scale and scale.x > 0.0 then return math.max(0.2, scale.x / CONFIG.referenceMeshScale) end
    return 1.0
end

local function ScaledConfig(k)
    local out = {}
    for key, value in pairs(CONFIG) do out[key] = value end
    for _, key in ipairs(SCALED_KEYS) do
        if type(out[key]) == "number" then out[key] = out[key] * k end
    end
    local function ScaleHit(hit)
        local copy = {}
        for key, value in pairs(hit) do copy[key] = value end
        for _, key in ipairs({ "forward", "right", "radius", "lunge" }) do
            if copy[key] then copy[key] = copy[key] * k end
        end
        return copy
    end
    for _, key in ipairs(SCALED_HITS) do
        local value = out[key]
        if type(value) == "table" then
            if value[1] then
                local list = {}
                for i, hit in ipairs(value) do list[i] = ScaleHit(hit) end
                out[key] = list
            else
                out[key] = ScaleHit(value)
            end
        end
    end
    out.bodyScale = k
    return out
end

-- 캡슐을 몸집에 맞춘다: 발 위치는 그대로 두고 키운 만큼 메시를 내린다 (메시 원점 = 발)
local function FitCapsule(k)
    if not mesh then return end
    if not capsuleBase then
        local ok = pcall(function()
            capsuleBase = { obj:GetCapsuleRadius(), obj:GetCapsuleHalfHeight(), mesh.Location.z }
        end)
        if not ok then capsuleBase = nil return end
    end
    local scale = Clamp(k, 1.0, CONFIG.capsuleScaleMax)
    local radius, half, meshZ = capsuleBase[1], capsuleBase[2], capsuleBase[3]
    local current = half
    pcall(function() current = obj:GetCapsuleHalfHeight() end)
    local fitted = current
    if pcall(function() return obj:TrySetCapsuleHalfHeight(half * scale) end) then
        pcall(function() fitted = obj:GetCapsuleHalfHeight() end)
    end
    pcall(function() obj:SetCapsuleRadius(math.min(radius * scale, fitted)) end)
    pcall(function()
        local location = mesh.Location
        mesh.Location = FVector(location.x, location.y, meshZ - (fitted - half))
    end)
    Core.Log(string.format("capsule radius %.2f half %.2f", math.min(radius * scale, fitted), fitted))
end

local function Reset()
    obj:AddTag("Boss")
    ClearFlightVisuals()
    if mesh and meshBase then SetLift(0.0) end
    mesh = GetComponentByName(CONFIG.meshName)
    local k = BodyScale()
    FitCapsule(k)
    meshBase = nil
    if mesh then pcall(function() meshBase = mesh.Location end) end
    cfg = Core.Setup(ScaledConfig(k), {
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
    Core.Log(string.format("body scale %.2f", cfg.bodyScale))
    for _, def in ipairs({ Intro, PhaseShift, Combo, Jab, Sweep, Stomp, Slam, Leap, DashStrike, Spin, Pound, DoublePound, Groggy,
        AirGrab, EmpRoar, ShieldChannel }) do
        asc:GiveAbility(def)
    end
    started = false
    brain = { last = nil, prev = nil, lightStreak = 0, heavyStreak = 0, chain = 0, stalkTime = 0.0, stalkSide = 1,
        read = NewRead(), airTime = 0, airHeight = 0, airTarget = nil, shieldUsed = {},
        groggy = 0.0, groggyIdle = 0.0, groggyLock = 0.0, groggyPending = false, groggyShown = nil }
    StopMontage(0.0)
    SetGroggyValue(0.0)
    SetGameValue("BossStunned", 0)
    SetGameValue("BossDead", 0)
    SetGameValue("BossActive", 0)
    arenaCenter = Core.GroundAt(obj.Location)
    ceilingClock, ceilingFxClock = cfg.ceilingInterval, 0
end

-- ---------- 엔진 콜백 ----------

function BeginPlay()
    Reset()
end

function OnReload()
    Reset()
end

function Tick(dt)
    if GetGameValue("CinematicActive", 0) > 0 then
        if started then Core.Stop() end
        return
    end
    Core.Tick(dt)
    if Core.IsDead() then return end
    -- 맞아도 밀리지 않는다: 경직·기절 클립(GetHit1 등)의 루트 모션이 몸을 뒤로 끌지 않게
    -- 그동안 매 프레임 지상 속도를 0으로 덮는다 (덮어쓰기는 프레임마다 풀리고, 루트 모션을 버린다).
    if asc:HasTag("State.Stunned") or asc:HasTag("State.Groggy") then SetVelocity(FVector(0, 0, 0)) end

    if not started then
        if Core.UpdateTarget(dt) then
            started = true
            asc:TryActivate("Ability.Boss.Intro")
        end
        return
    end
    UpdateGroggy(dt)
    UpdateRead(Core.GetTarget(), dt)
    local airTarget = Core.GetTarget()
    if airTarget ~= brain.airTarget then brain.airTime = 0; brain.airTarget = airTarget end
    brain.airHeight = airTarget and AirHeight(airTarget) or 0
    brain.airTime = brain.airHeight > cfg.airGrabMinHeight and (brain.airTime + dt) or 0
    UpdateCeiling(dt)
    if Core.IsBusy() then return end

    local targetActor = Core.UpdateTarget(dt)
    if not targetActor then
        SetCharging(false)
        Core.Stop()
        return
    end
    if brain.stalkTime > 0.0 and brain.airHeight <= cfg.airGrabMinHeight then
        Stalk(targetActor, dt)
        return
    end
    if ChoosePattern(targetActor) then return end
    Approach(targetActor)
end

Core.InstallMessages()
local NormalMechaHit = OnMechaHit
function OnMechaHit(damage, attacker, direction, position, ranged, attackId)
    if asc and asc:HasTag("Boss.ShieldChannel") then
        if shieldDome and shieldDome:IsValid() then
            local accepted = shieldDome:SendMessage("OnBossShieldHit", damage, attacker, direction, position, ranged, attackId)
            return accepted, "blocked"
        end
        return true, "blocked"
    end
    return NormalMechaHit(damage, attacker, direction, position, ranged, attackId)
end
function EndPlay() ClearFlightVisuals() end
