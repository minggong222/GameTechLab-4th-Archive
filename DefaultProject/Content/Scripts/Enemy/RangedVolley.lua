-- 한 번 발사한 탄 묶음. 사수와 독립적으로 피격과 수명을 처리한다.
local Core = require("Enemy/EnemyCore")

function BeginPlay()
    for _, spec in ipairs(GetSpawnArgs() or {}) do
        Core.FireGroundProjectile(spec)
    end
end

function Tick(dt)
    if not Core.TickProjectiles(dt) then obj:Destroy() end
end

function EndPlay()
    Core.ClearProjectiles()
end
