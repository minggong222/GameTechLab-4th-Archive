-- 훈련 표적은 공용 피해·사망 처리만 사용한다.
local Core = require("Enemy/EnemyCore")

local config = {
    maxHealth = 4,
    walkSpeed = 0,
    ignoreAlerts = true,
    knockback = 0.0,
    hitParticle = "Particles/BulletHitSpider.particle",
    deathParticle = "Particles/EnemySpiderDeath.particle",
}

function BeginPlay()
    Core.Setup(config)
end

function OnReload()
    BeginPlay()
end

function Tick(dt)
    Core.Tick(dt)
end

Core.InstallMessages()
