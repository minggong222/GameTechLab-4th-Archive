-- 근접 적 (EnemySpider): 몸을 낮췄다가 앞다리로 바닥을 내리찍는다.
-- Attack 애니메이션(66프레임, 24fps, 재생 속도 1.6): 31프레임에 몸을 밀고 40프레임에 앞다리가 바닥을 찍는다 → 1.02초.
-- 찍는 순간 흙먼지와 파편이 튀고, 맞으면 녹색 체액이 튄다. 죽을 때는 녹색 체액과 먼지가 터진다.
-- 메시 EnemySpider, 애님 블루프린트 Animations/EnemySpider.animblueprint 와 함께 쓴다.

require("Enemy/MeleeBrain")({
    maxHealth = 4,
    walkSpeed = 480.0,
    attackRange = 1.9,
    attackReach = 1.4,
    attackRadius = 1.0,
    windup = 39 / 24 / 1.6,
    recover = 0.5,
    cooldown = 1.1,

    swingParticle = "Particles/EnemySpiderSlam.particle",
    swingHeight = 0.1,
    impactParticle = "Particles/EnemySpiderBite.particle",
    swingShake = 0.06,
    hitParticle = "Particles/BulletHitSpider.particle", -- 맞은 자리에 띄운다 (EnemyCore)
    deathParticle = "Particles/EnemySpiderDeath.particle",
    -- 사운드: 작은 로봇 → 다른 로봇과 같은 강철 장갑 피격음(몸집이 작아 조금 높게), 기계 폭발, 서보 휘두르기 + 금속 타격
    hitSound = { "Sounds/Enemy/HitArmor1.wav", "Sounds/Enemy/HitArmor2.wav", "Sounds/Enemy/HitArmor3.wav" },
    hitSoundPitch = { 1.02, 1.18 },
    deathSound = "Sounds/Enemy/DeathRobot.wav",
    swingSound = "Sounds/Enemy/SwingServo.wav",
    swingSoundLead = 0.2,
    impactSound = "Sounds/Enemy/BladeImpact.wav",
})
