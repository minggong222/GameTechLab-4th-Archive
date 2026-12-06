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

-- 체력이 낮을수록 빨간 가장자리가 더 넓고 진해진다. 범위/불투명도는 0~1.
local VIGNETTE = {
    enabled = true,
    minOpacity = 0.10,
    maxOpacity = 0.78,
    minCoverage = 0.15,
    maxCoverage = 0.90,
    healthCurve = 1.2,
    hitBoost = 0.18, -- 맞은 순간 잠깐 더 진하게 표시.
    hitDuration = 0.35,
    attackSpeed = 18.0,
    recoverySpeed = 5.0,
}
local vignette = { opacity = 0.0, coverage = 0.0, flash = 0.0 }
local warnedMissingVignette = false

local function ApplyVignette(opacity, coverage)
    -- 새 렌더링 바인딩이 없는 실행 파일에서도 체력/피격 처리는 계속 동작해야 한다.
    if type(SetDamageVignette) == "function" then
        SetDamageVignette(opacity, coverage)
    elseif not warnedMissingVignette then
        warnedMissingVignette = true
        print("[Player Vignette] SetDamageVignette 바인딩이 없습니다. 비네팅은 생략하고 체력 처리는 유지합니다.")
    end
end

local function UpdateVignette(dt)
    local health = math.max(0.0, asc:Get("Health"))
    local maxHealth = math.max(1.0, asc:Get("MaxHealth"))
    local missing = 1.0 - math.min(1.0, health / maxHealth)
    local opacity, coverage = 0.0, 0.0
    if VIGNETTE.enabled and missing > 0.0 then
        local severity = missing ^ VIGNETTE.healthCurve
        opacity = VIGNETTE.minOpacity + (VIGNETTE.maxOpacity - VIGNETTE.minOpacity) * severity
        coverage = VIGNETTE.minCoverage + (VIGNETTE.maxCoverage - VIGNETTE.minCoverage) * severity
        opacity = math.min(1.0, opacity + vignette.flash * VIGNETTE.hitBoost)
    end
    local speed = opacity > vignette.opacity and VIGNETTE.attackSpeed or VIGNETTE.recoverySpeed
    local blend = 1.0 - math.exp(-math.max(0.0, dt) * speed)
    vignette.opacity = vignette.opacity + (opacity - vignette.opacity) * blend
    vignette.coverage = vignette.coverage + (coverage - vignette.coverage) * blend
    if opacity == 0.0 and vignette.opacity < 0.001 then vignette.opacity, vignette.coverage = 0.0, 0.0 end
    vignette.flash = math.max(0.0, vignette.flash - math.max(0.0, dt) / math.max(VIGNETTE.hitDuration, 0.001))
    ApplyVignette(vignette.opacity, vignette.coverage)
end

local function Publish()
    SetGameValue("PlayerHealth", asc:Get("Health"))
    SetGameValue("PlayerMaxHealth", asc:Get("MaxHealth"))
    SetGameValue("PlayerDead", asc:HasTag("State.Dead") and 1 or 0)
end

local function Die(spec)
    Publish()
    -- 래그돌 전 FPS 조작/진행 중인 무기 동작을 즉시 정리한다.
    obj:SendMessage("OnFPSPlayerDead")
    asc:CancelAllAbilities()
    if CONFIG.ragdollOnDeath then
        pcall(function() obj:StartRagdoll() end)
    end
    for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
        actor:SendMessage("OnPlayerDead", obj, spec and spec.instigator)
    end
end

local function Reset()
    vignette = { opacity = 0.0, coverage = 0.0, flash = 0.0 }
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
        if amount > 0 then vignette.flash = 1.0 end
        print(string.format("[Player] %s took %s damage from %s, hp %d", obj.Name, tostring(amount),
            spec.instigator and spec.instigator:IsValid() and spec.instigator.Name or "?", asc:Get("Health")))
        asc:ApplyEffectToSelf(Combat.InvulnerableEffect, { setByCaller = { Duration = CONFIG.invulnerableTime } })
    end)
    asc:On("Died", Die)

    -- 피격 연출 (GE_Damage의 Cue.Hit). 엔진 함수는 pcall에 직접 넘기면 액터를 못 찾는다. 함수로 감싼다
    asc:RegisterCue("Cue.Hit", function()
        if CONFIG.hitShake > 0.0 then pcall(function() StartCameraShake(CONFIG.hitShake) end) end
        pcall(function() StartHitStop(CONFIG.hitStop, 0.05) end)
        if CONFIG.hitSound then pcall(function() PlaySoundAtLocation(CONFIG.hitSound, obj.Location) end) end
    end)

    Publish()
    ApplyVignette(0.0, 0.0)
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
    if asc then
        asc:Tick(dt)
        UpdateVignette(dt)
    end
end

function EndPlay()
    ApplyVignette(0.0, 0.0)
end
