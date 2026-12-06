-- 메카(AMechaCharacter, C++)를 Lua GAS에 잇는 다리. C++ 생성자가 모든 메카에 ScriptComponent("MechaGASScript")로 붙인다.
--
-- ===== 체력 =====
--   진짜 체력은 C++ MechaHealthComponent에 있다 (배리어 흡수·메카 HUD·파괴 연출이 그쪽을 본다).
--   ASC의 Health/MaxHealth는 그 값을 CONFIG.maxHealth 기준으로 줄인 거울이다 (기본: C++ 1000 = GAS 30, 1 GAS ≈ 33 C++).
--   GE_Damage가 들어오면 MechaSet의 PostExecute가 C++로 넘긴다 (ApplyMechaPointDamage: 배리어가 있으면 배리어가 먼저 받는다).
--   C++ 쪽에서 깎이거나 수리된 체력도 매 Tick 다시 맞춘다. C++ 체력이 0이면 State.Dead + Died.
--
-- ===== 피해 주기 =====
--   메카 검·검기(C++)는 Lua 적이 단 받개(EnemyCore: AddMechaHitReceiver)를 친다 → 적의 OnMechaHit → Combat.ApplyDamage(메카, 적, raw).
--   GE_Damage가 raw × 메카 AttackPower(CONFIG.attackPower)로 바꾼다. 기본 0.1: 검 한 번 25 → 2.5, 3단 차지 75 → 7.5.
--   AttackPower를 올리는 버프 이펙트를 메카 ASC에 걸면 메카의 모든 공격이 세진다.
--
-- ===== 어빌리티 (이름은 프로젝트 전체에서 고유) =====
--   MechaMelee       Ability.Mecha.Melee        C++ 근접 콤보가 도는 동안 (State.Attacking)
--   MechaChargeSlash Ability.Mecha.ChargeSlash  우클릭 차지·차지 베기 동안 (State.Attacking)
--   MechaQuickBoost  Ability.Mecha.QuickBoost   퀵 부스트 시작 CONFIG.dodgeTime초 동안 State.Invulnerable (회피)
--   MechaAssault     Ability.Mecha.Assault      돌진(어설트 부스트) 중 부딪힌 적에게 들이받기 피해
--   MechaBarrier     Ability.Mecha.Barrier      배리어 키 → TryDeployMechaBarrier. 배리어가 있는 동안 State.Barrier
--   MechaLanding     Ability.Mecha.Landing      Event.Mecha.Landed 이벤트로 발동: 착지 충격파 (Mecha/MechaDrop.lua가 보낸다)
--   C++ 입력이 실제 공격을 돌리고, 이 스크립트가 매 Tick 그 상태를 읽어 어빌리티를 켜고 끈다.
--
-- ===== 플레이어일 때만 =====
--   조종 중인 폰일 때만 "Player" 태그를 달고 PlayerHealth / PlayerMaxHealth / PlayerDead를 쓴다
--   (떨어져 내려와 타기 전의 빈 메카를 적이 노리지 않게). 죽으면 "GameFlow" 액터에 OnPlayerDead를 보낸다.

local AbilitySystem = require("GAS/AbilitySystem")
local Attributes = require("GAS/Attributes")
local Ability = require("GAS/Ability")
local Combat = require("GAS/Combat")

local CONFIG = {
    maxHealth = 30,             -- GAS 기준 최대 체력 (C++ 최대 체력이 이 값으로 줄어든다)
    attackPower = 0.1,          -- 메카 C++ 피해(검 25) → GAS 피해 배율
    invulnerableTime = 0.4,     -- 맞은 뒤 무적
    dodgeTime = 0.3,            -- 퀵 부스트 회피 무적
    ramRadius = 2.6,            -- 돌진 들이받기 반경 (m)
    ramHeight = 3.0,
    ramDamage = 30,             -- 돌진 들이받기 raw 피해 (× AttackPower)
    ramStun = 0.6,
    landingRadius = 8.0,        -- 착지 충격파 기본 반경 (이벤트 payload.radius로 덮어쓴다)
    landingDamage = 60,         -- 가운데 raw 피해. 가장자리로 갈수록 40%까지 줄어든다
    landingStun = 1.2,
    hitShake = 0.2,
    hitStop = 0.04,
}

local asc
local scale = 50.0              -- C++ 체력 / GAS 체력
local isPlayer = false
local lastSpec
local hitId = 0
local state = {}                -- 이번 Tick의 C++ 메카 상태

-- ---------- C++ 체력과 맞추기 ----------

local function ReadDefense()
    local ok, health, maxHealth, destroyed, cooldown, barrierHealth, barrierRemaining = pcall(function()
        return obj:GetMechaDefenseState()
    end)
    if not ok or not health then return nil end
    return health, maxHealth, destroyed, cooldown, barrierHealth, barrierRemaining
end

local function Publish()
    if not isPlayer or not asc then return end
    SetGameValue("PlayerHealth", asc:Get("Health"))
    SetGameValue("PlayerMaxHealth", asc:Get("MaxHealth"))
    SetGameValue("PlayerDead", asc:HasTag("State.Dead") and 1 or 0)
end

-- C++ 체력을 ASC Health로 옮긴다. checkDeath가 false면 State.Dead·Died는 다음 Sync로 미룬다
local function Sync(checkDeath)
    if not asc then return end
    local health, maxHealth, destroyed = ReadDefense()
    if not health then return end
    scale = math.max(maxHealth or 1, 1) / CONFIG.maxHealth
    local mirrored = math.max(0, health) / scale
    if math.abs(asc:GetBase("Health") - mirrored) > 0.0001 then asc:SetBase("Health", mirrored) end
    if checkDeath ~= false and (destroyed or health <= 0) and not asc:HasTag("State.Dead") then
        asc:AddLooseTag("State.Dead")
        asc:Emit("Died", lastSpec)
    end
end

local function ForwardDamage(magnitude, spec)
    local instigator = spec and spec.instigator
    if instigator and not instigator:IsValid() then instigator = nil end
    local center = obj.Location + FVector(0, 0, 1.5)
    local origin
    if instigator then
        origin = instigator.Location + FVector(0, 0, 1.0)
    else
        local direction = spec and spec.context and spec.context.direction
        origin = direction and (center - direction * 5.0) or (center + FVector(0, 0, 5.0))
    end
    hitId = hitId + 1
    pcall(function()
        obj:ApplyMechaPointDamage(instigator or obj, magnitude * scale, origin, center, 7000000 + hitId)
    end)
end

local MechaSet = Attributes.Extend(Combat.Set, nil, function(set, attribute, magnitude, spec)
    if attribute == "Damage" then
        if magnitude <= 0 or set:HasTag("State.Dead") then return end
        lastSpec = spec
        local before = ReadDefense() or 0
        ForwardDamage(magnitude, spec)
        local after = ReadDefense() or before
        local lost = (before - after) / scale
        Sync(false)
        if lost > 0 then
            set:Emit("Damaged", lost, spec)
        else
            set:Emit("Blocked", magnitude, spec)   -- 배리어가 받았다
        end
        Sync() -- 0이 됐으면 Damaged 다음에 Died
    elseif attribute == "Healing" then
        if magnitude <= 0 or set:HasTag("State.Dead") then return end
        pcall(function() obj:RepairMecha(magnitude * scale) end)
        Sync()
        set:Emit("Healed", magnitude, spec)
    end
end)

-- ---------- 어빌리티 ----------

local function Horizontal(v) return FVector(v.x, v.y, 0) end

local function EnemiesNear(center, radius, height)
    local list = {}
    for _, actor in ipairs(GetActorsWithTag("Enemy")) do
        if actor:IsValid() then
            local offset = actor.Location - center
            if math.abs(offset.z) <= height and Horizontal(offset):Length() <= radius then
                list[#list + 1] = actor
            end
        end
    end
    return list
end

local MechaMelee = Ability.Define({
    name = "MechaMelee",
    tags = { "Ability.Mecha.Melee" },
    activationBlocked = { "State.Dead" },
    activationOwnedTags = { "State.Attacking" },
    OnTick = function(self)
        if not state.attacking or state.chargeSkill then self:End() end
    end,
})

local MechaChargeSlash = Ability.Define({
    name = "MechaChargeSlash",
    tags = { "Ability.Mecha.ChargeSlash" },
    activationBlocked = { "State.Dead" },
    activationOwnedTags = { "State.Attacking" },
    cancelAbilitiesWithTags = { "Ability.Mecha.Melee" },
    OnActivate = function(self) self.data.stage = 0 end,
    OnTick = function(self)
        if not state.charging and not state.chargeSkill then self:End() return end
        if (state.chargeStage or 0) > self.data.stage then
            self.data.stage = state.chargeStage
            self.asc:Log("charge stage " .. tostring(self.data.stage))
        end
    end,
})

local MechaQuickBoost = Ability.Define({
    name = "MechaQuickBoost",
    tags = { "Ability.Mecha.QuickBoost" },
    activationBlocked = { "State.Dead" },
    OnActivate = function(self)
        self:AddOwnedTag("State.Invulnerable")
        self:Delay(CONFIG.dodgeTime, function(instance) instance:RemoveOwnedTag("State.Invulnerable") end)
    end,
    OnTick = function(self)
        if not state.quickBoosting and self.elapsed >= CONFIG.dodgeTime then self:End() end
    end,
})

local MechaAssault = Ability.Define({
    name = "MechaAssault",
    tags = { "Ability.Mecha.Assault" },
    activationBlocked = { "State.Dead" },
    OnActivate = function(self) self.data.hit = {} end,
    OnTick = function(self)
        if not state.assaulting then self:End() return end
        for _, enemy in ipairs(EnemiesNear(obj.Location, CONFIG.ramRadius, CONFIG.ramHeight)) do
            if not self.data.hit[enemy.UUID] then
                self.data.hit[enemy.UUID] = true
                local direction = Horizontal(enemy.Location - obj.Location):Normalize()
                if Combat.ApplyDamage(obj, enemy, CONFIG.ramDamage, direction, enemy.Location) then
                    self:ApplyEffectToTarget(enemy, Combat.StunEffect, { setByCaller = { Duration = CONFIG.ramStun } })
                    pcall(function() StartCameraShake(0.25) end)
                end
            end
        end
    end,
})

local MechaBarrier = Ability.Define({
    name = "MechaBarrier",
    tags = { "Ability.Mecha.Barrier" },
    activationBlocked = { "State.Dead" },
    CanActivate = function()
        local _, _, _, cooldown = ReadDefense()
        return cooldown == nil or cooldown <= 0
    end,
    OnActivate = function(self)
        local ok, deployed = pcall(function() return obj:TryDeployMechaBarrier() end)
        if not ok or not deployed then self:Cancel() return end
        self:AddOwnedTag("State.Barrier")
    end,
    OnTick = function(self)
        local _, _, _, _, barrierHealth, remaining = ReadDefense()
        if self.elapsed > 0.2 and ((barrierHealth or 0) <= 0 or (remaining or 0) <= 0) then self:End() end
    end,
})

local MechaLanding = Ability.Define({
    name = "MechaLanding",
    tags = { "Ability.Mecha.Landing" },
    triggerEvents = { "Event.Mecha.Landed" },
    activationBlocked = { "State.Dead" },
    OnActivate = function(self, payload)
        payload = type(payload) == "table" and payload or {}
        local radius = payload.radius or CONFIG.landingRadius
        local damage = payload.damage or CONFIG.landingDamage
        local center = obj.Location
        local count = 0
        for _, enemy in ipairs(EnemiesNear(center, radius, 4.0)) do
            local offset = Horizontal(enemy.Location - center)
            local falloff = 1.0 - 0.6 * math.min(1.0, offset:Length() / radius)
            if Combat.ApplyDamage(obj, enemy, damage * falloff, offset:Normalize(), enemy.Location) then
                self:ApplyEffectToTarget(enemy, Combat.StunEffect, { setByCaller = { Duration = CONFIG.landingStun } })
                count = count + 1
            end
        end
        print(string.format("[MechaGAS] landing impact r=%.1f hit %d", radius, count))
        self:End()
    end,
})

local ABILITIES = { MechaMelee, MechaChargeSlash, MechaQuickBoost, MechaAssault, MechaBarrier, MechaLanding }

-- C++ 상태에 맞춰 어빌리티를 켠다 (끄는 것은 각 어빌리티의 OnTick이 한다)
local function Mirror(tag, on)
    if on and not asc:IsAbilityActive(tag) then asc:TryActivate(tag) end
end

local function ReadCombat()
    local ok, attacking, combo, chargeSkill, blade, quick, assault = pcall(function()
        return obj:GetMechaCombatState()
    end)
    if ok then
        state.attacking, state.combo, state.chargeSkill = attacking, combo, chargeSkill
        state.bladeActive, state.quickBoosting, state.assaulting = blade, quick, assault
    end
    local okCharge, charging, stage = pcall(function() return obj:GetMechaChargeState() end)
    if okCharge then state.charging, state.chargeStage = charging, stage end
end

-- ---------- 플레이어 ----------

local function UpdatePlayer()
    local pawn = GetPlayerPawn()
    local now = pawn ~= nil and pawn:IsValid() and pawn.UUID == obj.UUID
    if now == isPlayer then return end
    isPlayer = now
    if isPlayer then
        obj:AddTag("Player")
        Publish()
        print("[MechaGAS] " .. obj.Name .. " is now the player")
    else
        obj:RemoveTag("Player")
    end
end

local function Die(spec)
    asc:CancelAllAbilities()
    print("[MechaGAS] " .. obj.Name .. " destroyed")
    Publish()
    if isPlayer then
        for _, actor in ipairs(GetActorsWithTag("GameFlow")) do
            actor:SendMessage("OnPlayerDead", obj, spec and spec.instigator)
        end
    end
end

local function Reset()
    isPlayer = false
    lastSpec = nil
    state = {}
    asc = AbilitySystem.New(obj, {
        name = "Mecha",
        attributeSet = MechaSet,
        values = { MaxHealth = CONFIG.maxHealth, Health = CONFIG.maxHealth, AttackPower = CONFIG.attackPower },
        abilities = ABILITIES,
    })
    asc:On("AttributeChanged", function(name)
        if name == "Health" or name == "MaxHealth" then Publish() end
    end)
    asc:On("Damaged", function(amount, spec)
        print(string.format("[MechaGAS] took %.2f from %s, hp %.1f/%d", amount,
            spec and spec.instigator and spec.instigator:IsValid() and spec.instigator.Name or "?",
            asc:Get("Health"), CONFIG.maxHealth))
        asc:ApplyEffectToSelf(Combat.InvulnerableEffect, { setByCaller = { Duration = CONFIG.invulnerableTime } })
    end)
    asc:On("Died", Die)
    asc:RegisterCue("Cue.Hit", function()
        if not isPlayer then return end
        pcall(function() StartCameraShake(CONFIG.hitShake) end)
        pcall(function() StartHitStop(CONFIG.hitStop, 0.05) end)
    end)
    Sync()
    UpdatePlayer()
end

-- GetAbilitySystem / OnDamage / IsDead / Heal 메시지 (Combat.ApplyDamage·AbilitySystem.Find가 이걸로 찾는다)
Combat.InstallMessages(function() return asc end)

-- MechaController.lua의 배리어 키가 보낸다. ASC가 없으면 nil → 컨트롤러가 C++로 바로 편다
function ActivateMechaBarrier()
    if not asc then return nil end
    return asc:TryActivate("Ability.Mecha.Barrier") and true or false
end

-- 다른 스크립트가 착지 충격파를 부를 때: mecha:SendMessage("MechaLanded", radius, damage)
function MechaLanded(radius, damage)
    if not asc then return nil end
    asc:SendEvent("Event.Mecha.Landed", { radius = radius, damage = damage })
    return true
end

function BeginPlay()
    Reset()
end

function OnReload()
    Reset()
end

function Tick(dt)
    if not asc then return end
    UpdatePlayer()

    Sync()
    if not asc:HasTag("State.Dead") then
        ReadCombat()
        Mirror("Ability.Mecha.ChargeSlash", state.charging or state.chargeSkill)
        Mirror("Ability.Mecha.Melee", state.attacking and not state.chargeSkill)
        Mirror("Ability.Mecha.QuickBoost", state.quickBoosting)
        Mirror("Ability.Mecha.Assault", state.assaulting)
    end
    asc:Tick(dt)
end

function EndPlay()
    if isPlayer then obj:RemoveTag("Player") end
end
