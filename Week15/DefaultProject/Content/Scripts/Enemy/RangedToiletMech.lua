-- 원거리 적 (EnemyToiletMech): 양팔 총을 번갈아 연사한다.
-- Attack6Shoot 애니메이션(61프레임, 30fps)은 3, 9, 15, ... 프레임마다 팔이 반동으로 튄다 (0.2초 간격 10번).
-- 그 프레임마다 좌우 총구에서 번갈아 작고 빠른 탄을 쏘므로, 두 줄의 탄막이 만들어진다. 옆으로 비켜 피한다.
-- 조준 예고는 애니메이션보다 0.5초 먼저 시작한다.
-- 메시 EnemyToiletMech, 애님 블루프린트 Animations/EnemyToiletMechRanged.animblueprint 와 함께 쓴다.

local FRAME = 1.0 / 30.0
local ANIM_AT = 0.5

require("Enemy/RangedBrain")({
    maxHealth = 5,
    walkSpeed = 330.0,
    preferMin = 9.0,
    preferMax = 22.0,
    fireRange = 32.0,
    cooldown = 3.0,
    recover = 0.5,
    knockback = 4.0,

    boltSpeed = 15.0,
    boltRadius = 0.3,
    boltLifetime = 2.2,
    boltColor = { 1.0, 0.9, 0.3, 1.0 },
    muzzleFx = "Particles/EnemyToiletMechMuzzle.particle",
    trailFx = "Particles/EnemyToiletMechTracer.particle",
    trailHeight = 1.1,
    impactFx = "Particles/EnemyToiletMechImpact.particle",
    hitParticle = "Particles/BulletHitToiletMech.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemyRobotExplosion.particle",
    fireSound = "Sounds/Enemy/RapidShot.wav",
    firePitch = 1.0,         -- 이 값이 있으면 사격음 높이를 일제사격(volley)의 pitch 대신 이것으로 쓴다
    hitSound = { "Sounds/Enemy/HitArmorHeavy1.wav", "Sounds/Enemy/HitArmorHeavy2.wav" },
    deathSound = "Sounds/Enemy/DeathRobotHeavy.wav",
    fireVolume = 0.4,

    animAt = ANIM_AT,
    volleys = {
        { t = ANIM_AT + 3 * FRAME, muzzles = { { 0.9, 0.8, -0.34 } } },
        { t = ANIM_AT + 9 * FRAME, muzzles = { { 0.9, -0.8, -0.34 } } },
        { t = ANIM_AT + 15 * FRAME, muzzles = { { 0.9, 0.8, -0.34 } } },
        { t = ANIM_AT + 21 * FRAME, muzzles = { { 0.9, -0.8, -0.34 } } },
        { t = ANIM_AT + 27 * FRAME, muzzles = { { 0.9, 0.8, -0.34 } } },
        { t = ANIM_AT + 33 * FRAME, muzzles = { { 0.9, -0.8, -0.34 } } },
        { t = ANIM_AT + 39 * FRAME, muzzles = { { 0.9, 0.8, -0.34 } } },
        { t = ANIM_AT + 45 * FRAME, muzzles = { { 0.9, -0.8, -0.34 } } },
        { t = ANIM_AT + 51 * FRAME, muzzles = { { 0.9, 0.8, -0.34 } } },
        { t = ANIM_AT + 57 * FRAME, muzzles = { { 0.9, -0.8, -0.34 } } },
    },
})
