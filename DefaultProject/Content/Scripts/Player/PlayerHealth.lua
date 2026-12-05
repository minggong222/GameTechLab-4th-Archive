-- 플레이어의 어빌리티 시스템(ASC) 주인. 체력·피격·사망을 GAS로 처리한다.
-- 플레이어 캐릭터 액터에 ScriptComponent로 붙인다. 플레이어 C++ 클래스의 체력과는 따로 센다.
-- 같은 액터의 다른 스크립트(PlayerMeleeBridge 등)는 AbilitySystem.Find(obj)로 이 ASC를 찾아 어빌리티를 받는다.
--
-- 데미지 규약은 GAS/Combat.lua 맨 위를 본다 (OnDamage / IsDead / Heal 메시지도 그대로 받는다).
-- 신호 (게임 흐름·UI 담당과의 약속):
--   GetGameValue("PlayerHealth"), GetGameValue("PlayerMaxHealth")
--   GetGameValue("PlayerDead")  죽으면 1
--   죽을 때 "GameFlow" 태그가 붙은 액터마다 SendMessage("OnPlayerDead", player, instigator)를 보낸다.

local AbilitySystem = require("GAS/AbilitySystem")
local Combat = require("GAS/Combat")

local CONFIG = {
    maxHealth = 10,
    attackPower = 1,
    invulnerableTime = 0.6,     -- 맞은 뒤 이 시간 동안은 다시 맞지 않는다 (GE_Invulnerable)
    hitShake = 0.25,
    hitStop = 0.05,
    ragdollOnDeath = true,
    hitSound = nil,             -- 피격 사운드 경로 (선택)
}

local asc

local function Publish()
    SetGameValue("PlayerHealth", asc:Get("Health"))
    SetGameValue("PlayerMaxHealth", asc:Get("MaxHealth"))
    SetGameValue("PlayerDead", asc:HasTag("State.Dead") and 1 or 0)
end

local function Die(spec)
    Publish()
    asc:CancelAllAbilities()
    if CONFIG.ragdollOnDeath then
        pcall(function() obj:StartRagdoll() end)
    end
    for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
        actor:SendMessage("OnPlayerDead", obj, spec and spec.instigator)
    end
end

local function Reset()
    asc = AbilitySystem.New(obj, {
        name = "Player",
        attributeSet = Combat.Set,
        values = {
            MaxHealth = CONFIG.maxHealth,
            Health = CONFIG.maxHealth,
            AttackPower = CONFIG.attackPower,
        },
    })
    obj:AddTag("Player")

    asc:On("AttributeChanged", function(name)
        if name == "Health" or name == "MaxHealth" then Publish() end
    end)
    asc:On("Damaged", function(amount, spec)
        print(string.format("[Player] %s took %s damage from %s, hp %d", obj.Name, tostring(amount),
            spec.instigator and spec.instigator:IsValid() and spec.instigator.Name or "?", asc:Get("Health")))
        asc:ApplyEffectToSelf(Combat.InvulnerableEffect, { setByCaller = { Duration = CONFIG.invulnerableTime } })
    end)
    asc:On("Died", Die)

    -- 피격 연출 (GE_Damage의 Cue.Hit). 엔진 함수는 pcall에 직접 넘기면 액터를 못 찾는다. 함수로 감싼다
    asc:RegisterCue("Cue.Hit", function()
        pcall(function() StartCameraShake(CONFIG.hitShake) end)
        pcall(function() StartHitStop(CONFIG.hitStop, 0.05) end)
        if CONFIG.hitSound then pcall(function() PlaySoundAtLocation(CONFIG.hitSound, obj.Location) end) end
    end)

    Publish()
end

-- GetAbilitySystem / OnDamage / IsDead / Heal 메시지를 받는다
Combat.InstallMessages(function() return asc end)

function BeginPlay()
    Reset()
end

function OnReload()
    Reset()
end

function Tick(dt)
    if asc then asc:Tick(dt) end
end
