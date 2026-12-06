-- 근접 적 (EnemyToiletMech): 팔을 크게 뒤로 젖혔다가 휘둘러 내려친다. 느리지만 넓고 세다.
-- Attack1 애니메이션(101프레임, 30fps, 재생 속도 1.6): 55프레임에 팔이 가장 빠르게 앞으로 나온다 → 1.13초.
-- 젖히는 동안 팔에 주황 불꽃이 모이고, 내려치는 순간 충격파와 불꽃·먼지가 퍼진다.
-- 메시 EnemyToiletMech, 애님 블루프린트 Animations/EnemyToiletMech.animblueprint 와 함께 쓴다.

require("Enemy/MeleeBrain")({
    maxHealth = 7,
    walkSpeed = 330.0,
    knockback = 4.0,
    attackRange = 2.0,
    attackReach = 1.5,
    attackRadius = 1.4,
    windup = 54 / 30 / 1.6,
    recover = 0.7,
    cooldown = 1.8,
    damage = 2,

    windupParticle = "Particles/EnemyToiletMechCharge.particle",
    windupOffset = { 0.2, -0.8, 0.0 },  -- 뒤로 젖힌 왼팔 쪽
    windupLifetime = 1.4,
    swingParticle = "Particles/EnemyToiletMechSmash.particle",
    swingHeight = 0.2,
    impactParticle = "Particles/EnemyMechImpact.particle",
    swingShake = 0.25,
    hitParticle = "Particles/BulletHitToiletMech.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemyRobotExplosion.particle",
    hitSound = { "Sounds/Enemy/HitMetal1.wav", "Sounds/Enemy/HitMetal2.wav", "Sounds/Enemy/HitMetal3.wav" },
    deathSound = "Sounds/Enemy/DeathRobot.wav",
    swingSound = "Sounds/Enemy/SwingHeavy.wav",
    impactSound = "Sounds/Enemy/HeavyImpact.wav",
})
