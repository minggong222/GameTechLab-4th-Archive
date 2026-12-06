-- 원거리 적: 대상과 일정 거리를 유지하며, 조준 예고(바닥 점선) 뒤 바닥을 미끄러지는 구체를 쏜다.
-- 너무 가까우면 뒷걸음질, 너무 멀면 다가간다. 체력이 낮고 맞으면 잘 밀린다.
-- Character 액터에 ScriptComponent로 붙인다 (메시·애님 블루프린트는 에디터에서 지정).
-- 스포너에서: SpawnActor("Character", pos, nil, { script = "Content/Scripts/Enemy/RangedEnemy.lua",
--                                                 args = { maxHealth = 3 } })
-- 데미지 규약과 태그는 EnemyCore.lua 맨 위를, 공격 타임라인(volleys)은 RangedBrain.lua 맨 위를 본다.
-- 모델 전용 버전: RangedMech.lua, RangedDrone.lua, RangedToiletMech.lua

local CONFIG = {
    maxHealth = 3,
    walkSpeed = 350.0,
    detectionRadius = 40.0,
    loseRadius = 50.0,
    knockback = 7.0,

    preferMin = 6.0,        -- 대상이 이보다 가까우면 물러난다
    preferMax = 12.0,       -- 대상이 이보다 멀면 다가간다
    fireRange = 16.0,       -- 이 거리 안이면 쏠 수 있다
    aimTime = 0.8,          -- 조준 예고 시간: 이 동안 멈추고 방향을 고정한다
    recover = 0.4,
    cooldown = 2.0,
    retreatScale = 0.7,     -- 뒷걸음질 속도 비율

    boltSpeed = 9.0,
    boltRadius = 0.5,
    boltDamage = 1,
    boltLifetime = 2.5,
    shots = 1,              -- 한 번에 쏘는 발 수 (2 이상이면 부채꼴)
    spreadDegrees = 15.0,   -- 부채꼴 사이 각도

    aimMontage = nil,       -- 조준 시작 몽타주 (선택)
    fireSound = "Sounds/Enemy/LaserShot.wav",
    firePitch = 1.0,
    hitSound = { "Sounds/Enemy/HitMetal1.wav", "Sounds/Enemy/HitMetal2.wav", "Sounds/Enemy/HitMetal3.wav" },
    deathSound = "Sounds/Enemy/DeathRobot.wav",
    fireFx = nil,           -- 쏠 때 켤 파티클 컴포넌트 이름 (선택)
    deathShake = 0.1,
}

require("Enemy/RangedBrain")(CONFIG)
