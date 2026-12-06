-- 근접 적: 대상 탐색 → 추적 → 예고 후 휘두르기 → 경직, 맞으면 밀려나고 체력이 0이면 래그돌.
-- Character 액터에 ScriptComponent로 붙인다 (메시·애님 블루프린트는 에디터에서 지정).
-- 스포너에서: SpawnActor("Character", pos, nil, { script = "Content/Scripts/Enemy/MeleeEnemy.lua",
--                                                 args = { maxHealth = 8, damage = 2 } })
-- 데미지 규약과 태그는 EnemyCore.lua 맨 위를, 파티클 옵션은 MeleeBrain.lua 맨 위를 본다.
-- 모델 전용 버전: MeleeWarrior.lua, MeleeSpider.lua, MeleeToiletMech.lua

local CONFIG = {
    maxHealth = 5,
    walkSpeed = 400.0,
    detectionRadius = 50.0,
    loseRadius = 65.0,

    attackRange = 1.6,      -- 대상이 이 거리 안이면 공격을 시작한다
    attackReach = 1.0,      -- 몸 앞 이 거리 지점을 중심으로
    attackRadius = 1.0,     -- 이 반경 안을 때린다
    windup = 0.6,           -- 예고 시간: 이 동안 방향을 고정하고 멈춘다 (피할 수 있는 시간)
    recover = 0.5,          -- 휘두른 뒤 멈춰 있는 시간
    cooldown = 1.2,         -- 다음 공격까지 최소 간격
    damage = 1,

    attackMontage = nil,    -- 공격 몽타주 경로 (선택). 예고가 시작될 때 재생한다
    hitMontage = nil,
    swingSound = "Sounds/Enemy/SwingServo.wav", -- 휘두를 때 사운드 경로 (선택)
    swingSoundLead = 0.2,
    hitSound = { "Sounds/Enemy/HitArmor1.wav", "Sounds/Enemy/HitArmor2.wav", "Sounds/Enemy/HitArmor3.wav" },
    deathSound = "Sounds/Enemy/DeathRobot.wav",
    swingFx = nil,          -- 휘두를 때 켤 파티클 컴포넌트 이름 (선택)
    hitShake = 0.0,
    deathShake = 0.15,
}

require("Enemy/MeleeBrain")(CONFIG)
