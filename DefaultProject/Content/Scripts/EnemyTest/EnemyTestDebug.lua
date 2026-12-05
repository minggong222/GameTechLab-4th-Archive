-- EnemyTest 씬 전용 디버그 키 (플레이어 액터에 붙인다). 실제 게임 씬에는 붙이지 않는다.
--   1 : 가장 가까운 적에게 1 피해 (플레이어가 때린 것으로)
--   2 : 가장 가까운 적에게 5 피해
--   3 : 보스에게 5 피해 (거리 무관)
--   H : 플레이어 체력 회복
--   T : 플레이어를 방 가운데(-6, -2)로 순간이동 (보스 원거리 패턴 확인용)
--   G : 무적 토글 (매 프레임 회복). 시작할 때 켜져 있다
-- 보스 게임 값(BossActive/BossHealth/BossPhase/BossDead)과 EnemyKilled가 바뀌면 로그에 남긴다.

local god = false
local watched = { "BossActive", "BossHealth", "BossPhase", "BossDead", "EnemyKilled", "PlayerHealth", "PlayerDead" }
local last = {}

local function NearestEnemy()
    local best, bestDistance
    for _, actor in ipairs(GetActorsWithTag("Enemy")) do
        local d = (actor.Location - obj.Location):Length()
        if not best or d < bestDistance then best, bestDistance = actor, d end
    end
    return best
end

local function Hit(actor, amount)
    if not actor then print("[Debug] no enemy") return end
    local ok = actor:SendMessage("OnDamage", amount, obj, actor.Location - obj.Location)
    print(string.format("[Debug] %s <- %d damage, accepted=%s", actor.Name, amount, tostring(ok)))
end

function BeginPlay()
    god = true
    last = {}
end

function Tick(dt)
    if IsKeyPressed("1") then Hit(NearestEnemy(), 1) end
    if IsKeyPressed("2") then Hit(NearestEnemy(), 5) end
    if IsKeyPressed("3") then Hit(GetActorByName("Boss"), 5) end
    if IsKeyPressed("T") then
        pcall(function() obj:CancelNavigationMove() end)
        obj.Location = FVector(-6.0, -2.0, obj.Location.z + 0.5)
        print("[Debug] teleported to " .. tostring(obj.Location))
    end
    if IsKeyPressed("H") then obj:SendMessage("Heal", 100) end
    if IsKeyPressed("G") then
        god = not god
        print("[Debug] god " .. tostring(god))
    end
    if god then obj:SendMessage("Heal", 100) end

    for _, key in ipairs(watched) do
        local value = GetGameValue(key, -1)
        if value ~= last[key] then
            last[key] = value
            print(string.format("[Debug] %s = %s", key, tostring(value)))
        end
    end
end
