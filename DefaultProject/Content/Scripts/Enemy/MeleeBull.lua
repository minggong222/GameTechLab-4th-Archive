-- 근접 적 (BossBull 메시를 일반 적으로 쓴다): 점령 구간에 나오는 거대 기계 황소.
-- 동작은 MeleeEnemy.lua와 같고, 맞으면 달군 불꽃·파편이 튀고 죽으면 로봇 폭발.
-- 메시 BossBull, 애님 블루프린트 Animations/BossBull.animblueprint 와 함께 쓴다 (EnemySpawner의 MeleeBull 프리셋).

require("Enemy/MeleeBrain")({
    maxHealth = 5,
    walkSpeed = 400.0,
    detectionRadius = 35.0,
    loseRadius = 45.0,

    attackRange = 1.6,
    attackReach = 1.0,
    attackRadius = 1.0,
    windup = 0.6,
    recover = 0.5,
    cooldown = 1.2,
    damage = 1,

    hitParticle = "Particles/BulletHitBull.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemyRobotExplosion.particle",
    hitSound = { "Sounds/Enemy/HitMetal1.wav", "Sounds/Enemy/HitMetal2.wav", "Sounds/Enemy/HitMetal3.wav" },
    deathSound = "Sounds/Enemy/DeathRobot.wav",
    windupSound = "Sounds/Enemy/BullAttack.wav",
    swingSound = "Sounds/Enemy/SwingServo.wav",
    impactSound = "Sounds/Enemy/HeavyImpact.wav",
    deathShake = 0.15,
})
