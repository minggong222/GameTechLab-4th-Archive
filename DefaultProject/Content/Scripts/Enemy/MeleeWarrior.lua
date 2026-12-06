-- 근접 적 (EnemyWarrior): 칼을 머리 위로 들어 올렸다가 앞으로 내리친다.
-- Slash 애니메이션(65프레임, 24fps, 재생 속도 1.8): 46프레임에 칼이 앞으로 가장 멀리 나간다 → 1.04초.
-- 칼날이 파랗게 빛나며 들어 올려지고, 내리치는 순간 파란 참격이 앞으로 뻗는다.
-- 메시 EnemyWarrior, 애님 블루프린트 Animations/EnemyWarrior.animblueprint 와 함께 쓴다.

require("Enemy/MeleeBrain")({
    maxHealth = 5,
    walkSpeed = 420.0,
    attackRange = 1.8,
    attackReach = 1.3,
    attackRadius = 1.2,
    windup = 45 / 24 / 1.8,
    recover = 0.45,
    cooldown = 1.4,

    windupParticle = "Particles/EnemyWarriorCharge.particle",
    windupOffset = { 0.3, 0.4, 0.9 },   -- 머리 위로 든 칼 쪽
    windupLifetime = 1.4,
    swingParticle = "Particles/EnemyWarriorSlash.particle",
    swingHeight = 0.9,
    impactParticle = "Particles/EnemyWarriorImpact.particle",
    swingShake = 0.08,
    hitParticle = "Particles/BulletHitWarrior.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemyRobotExplosion.particle",
    hitSound = { "Sounds/Enemy/HitMetal1.wav", "Sounds/Enemy/HitMetal2.wav", "Sounds/Enemy/HitMetal3.wav" },
    deathSound = "Sounds/Enemy/DeathRobot.wav",
    swingSound = "Sounds/Enemy/SwingServo.wav",
    impactSound = "Sounds/Enemy/HitHeavyMetal.wav",
    ragdollOnDeath = false, -- 래그돌 대신 Death 애니메이션(EnemyWarrior_Armature_Death)으로 뒤로 쓰러진다
})
