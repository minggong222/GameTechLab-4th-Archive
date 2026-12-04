-- 플레이어가 Lua 적에게 맞도록 OnDamage/IsDead 메시지를 받는다 (EnemyCore.lua의 데미지 규약).
-- 플레이어 캐릭터 액터에 ScriptComponent로 붙인다. 플레이어 C++ 클래스의 체력과는 따로 센다.
-- 신호 (게임 흐름·UI 담당과의 약속):
--   GetGameValue("PlayerHealth"), GetGameValue("PlayerMaxHealth")
--   GetGameValue("PlayerDead")  죽으면 1
--   죽을 때 "GameFlow" 태그가 붙은 액터마다 SendMessage("OnPlayerDead", player)를 보낸다.

local CONFIG = {
    maxHealth = 10,
    invulnerableTime = 0.6,     -- 맞은 뒤 이 시간 동안은 다시 맞지 않는다
    hitShake = 0.25,
    hitStop = 0.05,
    ragdollOnDeath = true,
    hitSound = nil,             -- 피격 사운드 경로 (선택)
}

local health
local dead
local invulnerableTimer

local function Publish()
    SetGameValue("PlayerHealth", health)
    SetGameValue("PlayerMaxHealth", CONFIG.maxHealth)
    SetGameValue("PlayerDead", dead and 1 or 0)
end

local function Reset()
    health = CONFIG.maxHealth
    dead = false
    invulnerableTimer = 0.0
    obj:AddTag("Player")
    Publish()
end

local function Die(instigator)
    dead = true
    Publish()
    if CONFIG.ragdollOnDeath then
        pcall(function() obj:StartRagdoll() end)
    end
    for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
        actor:SendMessage("OnPlayerDead", obj, instigator)
    end
end

function BeginPlay()
    Reset()
end

function OnReload()
    Reset()
end

function Tick(dt)
    if invulnerableTimer > 0.0 then invulnerableTimer = invulnerableTimer - dt end
end

function OnDamage(amount, instigator, direction)
    if dead or invulnerableTimer > 0.0 then return nil end
    amount = tonumber(amount) or 1
    if amount <= 0 then return nil end

    health = math.max(0, health - amount)
    print(string.format("[Player] %s took %s damage from %s, hp %d", obj.Name, tostring(amount),
        instigator and instigator:IsValid() and instigator.Name or "?", health))
    invulnerableTimer = CONFIG.invulnerableTime
    -- 엔진 함수는 pcall에 직접 넘기면 액터를 못 찾는다. 함수로 감싼다
    pcall(function() StartCameraShake(CONFIG.hitShake) end)
    pcall(function() StartHitStop(CONFIG.hitStop, 0.05) end)
    if CONFIG.hitSound then pcall(function() PlaySoundAtLocation(CONFIG.hitSound, obj.Location) end) end

    if health <= 0 then
        Die(instigator)
    else
        Publish()
    end
    return true
end

function IsDead()
    return dead
end

-- 회복 등: player:SendMessage("Heal", 3)
function Heal(amount)
    if dead then return nil end
    health = math.min(CONFIG.maxHealth, health + (tonumber(amount) or 0))
    Publish()
    return true
end
