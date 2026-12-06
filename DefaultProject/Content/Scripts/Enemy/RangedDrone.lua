-- 원거리 적 (EnemyDrone): 기수를 숙여 에너지를 모았다가, 크고 느린 에너지 구체를 한 발 쏜다.
-- Fire 애니메이션(30프레임, 30fps): 1~12프레임 충전(기수 숙임), 13프레임에 뒤로 튕기며 기수가 들린다.
-- 조준 예고는 애니메이션보다 0.3초 먼저 시작한다.
-- 메시 EnemyDrone, 애님 블루프린트 Animations/EnemyDrone.animblueprint 와 함께 쓴다.

local FRAME = 1.0 / 30.0
local ANIM_AT = 0.3

require("Enemy/RangedBrain")({
    maxHealth = 2,
    walkSpeed = 420.0,
    preferMin = 10.0,
    preferMax = 22.0,
    fireRange = 34.0,
    cooldown = 2.2,
    recover = 0.4,

    boltSpeed = 6.5,
    boltRadius = 0.8,
    boltLifetime = 5.4,
    boltColor = { 0.3, 0.8, 1.0, 1.0 },
    muzzleFx = "Particles/EnemyDroneOrbBurst.particle",
    chargeFx = "Particles/EnemyDroneCharge.particle",  -- 조준 시작부터 기수 앞에 빛이 모이고, 발사 순간 가장 밝다
    chargeAt = 0.0,
    chargeLifetime = 1.2,
    chargeMuzzle = { 0.7, 0.0, 0.0 },
    trailFx = "Particles/EnemyDroneOrbTrail.particle",
    trailHeight = 1.4,
    impactFx = "Particles/EnemyDroneImpact.particle",
    hitParticle = "Particles/BulletHitDrone.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemyRobotExplosion.particle",
    fireSound = "Sounds/Enemy/PlasmaShot.wav",
    firePitch = 1.0,        -- 이 값이 있으면 사격음 높이를 일제사격(volley)의 pitch 대신 이것으로 쓴다
    fireVolume = 0.7,
    hitSound = { "Sounds/Enemy/HitArmor1.wav", "Sounds/Enemy/HitArmor2.wav", "Sounds/Enemy/HitArmor3.wav" },
    hitSoundPitch = { 1.05, 1.25 }, -- 작고 가벼운 기체라 같은 장갑음을 조금 높게
    deathSound = "Sounds/Enemy/DeathRobot.wav",

    animAt = ANIM_AT,
    volleys = {
        { t = ANIM_AT + 11.5 * FRAME, muzzles = { { 0.7, 0.0, 0.0 } }, pitch = 0.7 },
    },
})
