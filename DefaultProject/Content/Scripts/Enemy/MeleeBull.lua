-- 근접 적 (BossBull 메시를 일반 적으로 쓴다): 점령 구간에 나오는 거대 기계 황소.
-- 동작은 MeleeEnemy.lua와 같고, 맞으면 달군 불꽃·파편이 튀고 죽으면 로봇 폭발.
-- 메시 BossBull, 애님 블루프린트 Animations/BossBull.animblueprint 와 함께 쓴다 (EnemySpawner의 MeleeBull 프리셋).

require("Enemy/MeleeBrain")({
    maxHealth = 5,
    walkSpeed = 400.0,
    detectionRadius = 50.0,
    loseRadius = 65.0,

    attackRange = 1.6,
    attackReach = 1.0,
    attackRadius = 1.0,
    windup = 0.6,
    recover = 0.5,
    cooldown = 1.2,
    damage = 1,

    hitParticle = "Particles/BulletHitBull.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemyRobotExplosion.particle",
    -- 사운드: 거대 기계 → 두꺼운 장갑 피격음, 증기 콧김+엔진 예고, 유압 팔 휘두르기
    hitSound = { "Sounds/Enemy/HitArmorHeavy1.wav", "Sounds/Enemy/HitArmorHeavy2.wav" },
    deathSound = "Sounds/Enemy/DeathRobotHeavy.wav",
    windupSound = "Sounds/Enemy/BullSnort.wav",
    swingSound = "Sounds/Enemy/SwingMechArm.wav",
    swingSoundLead = 0.35,
    impactSound = "Sounds/Enemy/HeavyImpact.wav",
    deathShake = 0.15,
})
