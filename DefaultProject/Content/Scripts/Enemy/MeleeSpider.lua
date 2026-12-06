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
    -- 사운드: 생물 → 키틴 껍질+체액 피격음, 비명 예고, 다리가 바닥을 찍는 소리(타격 순간)
    hitSound = { "Sounds/Enemy/HitCreature1.wav", "Sounds/Enemy/HitCreature2.wav" },
    deathSound = "Sounds/Enemy/DeathCreature.wav",
    windupSound = "Sounds/Enemy/SpiderScreech.wav",
    swingSound = "Sounds/Enemy/SpiderSlam.wav",
})
