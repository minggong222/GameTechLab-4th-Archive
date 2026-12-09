-- 원거리 적 (EnemyMech): 위·아래 쌍산탄총을 차례로 쏜다.
-- Fire 애니메이션(44프레임, 30fps): 19프레임에 위 총 한 쌍, 29프레임에 아래 총 한 쌍이 반동으로 튄다.
-- 산탄은 짧고 넓게 퍼지므로 가까이서 위험하고, 멀리서는 사이로 피할 수 있다.
-- 메시 EnemyMech, 애님 블루프린트 Animations/EnemyMech.animblueprint 와 함께 쓴다.

local FRAME = 1.0 / 30.0

require("Enemy/RangedBrain")({
    -- 샷건이라 거리를 벌리지 않고 파고든다: 가까이 붙어 빠르게 옆걸음하며, 움직이는 쪽을 앞질러 쏜다
    maxHealth = 6,
    walkSpeed = 460.0,
    preferMin = 3.5,
    preferMax = 8.0,
    minFireDistance = 0.0,  -- 바로 앞에 붙어도 쏜다 (물러나지 않고)
    fireRange = 26.0,
    cooldown = 1.5,
    recover = 0.3,
    strafeScale = 0.9,
    strafeTime = { 0.6, 1.4 },
    leadTarget = 0.85,
    trackDuringAttack = true,

    boltSpeed = 18.0,
    boltRadius = 0.35,
    boltLifetime = 1.5,
    boltColor = { 1.0, 0.55, 0.15, 1.0 },
    shots = 4,
    spreadDegrees = 9.0,
    muzzleFx = "Particles/EnemyMechShotgunBlast.particle",
    trailFx = "Particles/EnemyMechPelletTrail.particle",
    trailHeight = 1.2,
    impactFx = "Particles/EnemyMechImpact.particle",
    hitParticle = "Particles/BulletHitMech.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemyRobotExplosion.particle",
    fireSound = "Sounds/Enemy/ShotgunBlast.wav",
    firePitch = 1.0,        -- 이 값이 있으면 사격음 높이를 일제사격(volley)의 pitch 대신 이것으로 쓴다
    fireVolume = 0.8,
    hitSound = { "Sounds/Enemy/HitArmor1.wav", "Sounds/Enemy/HitArmor2.wav", "Sounds/Enemy/HitArmor3.wav" },
    deathSound = "Sounds/Enemy/DeathRobot.wav",

    animAt = 0.0,
    volleys = {
        -- 총구 위치(앞, 오른쪽, 위)는 총 뼈(ShotgunTop/Bot) 위치를 메시 스케일 0.0035로 옮긴 값 (위는 캡슐 중심 기준)
        { t = 18.5 * FRAME, muzzles = { { 1.0, 0.72, -0.06 }, { 1.0, -0.72, -0.06 } }, pitch = 1.1 },
        { t = 28.5 * FRAME, muzzles = { { 1.0, 0.43, -0.38 }, { 1.0, -0.43, -0.38 } }, pitch = 1.25 },
    },
})
