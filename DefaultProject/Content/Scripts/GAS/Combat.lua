-- GAS: 전투 공통 — 어트리뷰트 셋, 자주 쓰는 이펙트, 데미지 주고받기, 메시지 핸들러.
--
-- ===== 데미지 규약 =====
--   피해 주기 : Combat.ApplyDamage(instigator, target, amount, direction, hitPoint)
--              hitPoint(선택): 맞은 월드 위치. spec.context.hitPoint로 전달되어 피격 파티클 위치로 쓰인다
--               대상에 ASC가 있으면 GE_Damage 이펙트를 적용하고, 없으면 예전처럼 OnDamage 메시지를 보낸다.
--               실제로 피해가 들어갔으면 true.
--   예전 메시지 : target:SendMessage("OnDamage", amount, instigator, direction) 도 그대로 동작한다
--               (Combat.InstallMessages가 받아서 GE_Damage로 바꾼다).
--   생존 확인 : Combat.IsAlive(actor). ASC가 있으면 State.Dead 태그, 없으면 IsDead 메시지로 본다.
--   회복     : Combat.Heal(target, amount) 또는 target:SendMessage("Heal", amount)
--
-- 데미지 크기 = setByCaller.Damage × 시전자 AttackPower (시전자 ASC가 없으면 1).
--   시전자가 메카(ASC.isMecha)면 받는 쪽 ASC.mechaDamageTaken(없으면 1)을 더 곱한다.
-- 받는 쪽은 State.Dead / State.Invulnerable이면 막힌다. 들어가면 Damaged(amount, spec) 이벤트, 체력이 0이면 Died(spec).

local Tags = require("GAS/Tags")
local Attributes = require("GAS/Attributes")
local Effect = require("GAS/Effect")
local AbilitySystem = require("GAS/AbilitySystem")

local Combat = {}
local barrierAttackId = 0

-- Native fields own C++ durability; use the protected robot's GAS/C++ scale once.
local function DamageBarrier(instigator, barrier, amount, hitPoint)
    local owner = barrier:GetMechaBarrierOwner()
    if not owner or not owner:IsValid() then return false end
    local _, maximum = owner:GetMechaDefenseState()
    local ownerAsc = AbilitySystem.Find(owner)
    local sourceAsc = instigator and AbilitySystem.Find(instigator) or nil
    local scale = maximum / math.max(1, ownerAsc and ownerAsc:Get("MaxHealth") or maximum)
    local power = sourceAsc and sourceAsc:Get("AttackPower", 1) or 1
    barrierAttackId = barrierAttackId + 1
    return barrier:AbsorbMechaBarrierDamage(instigator or owner, amount * power * scale,
        9000000 + barrierAttackId, hitPoint or barrier.Location)
end

-- ---------- 어트리뷰트 셋 ----------

Combat.Set = Attributes.Define({
    attributes = {
        MaxHealth = { default = 10, min = 1 },
        Health = { default = 10, min = 0, max = "MaxHealth" },
        AttackPower = { default = 1, min = 0 },     -- 주는 피해 배율
        MoveSpeed = { default = 400, min = 0 },     -- CharacterMovement MaxWalkSpeed (cm/s)
        Poise = { default = 0, min = 0 },           -- 경직 저항: 누적 피해가 이 값을 넘을 때만 경직
        Damage = { meta = true },                   -- 받는 피해 (즉시 이펙트 전용)
        Healing = { meta = true },                  -- 받는 회복 (즉시 이펙트 전용)
    },
    PostExecute = function(asc, attribute, magnitude, spec)
        if attribute == "Damage" then
            if magnitude <= 0 or asc:HasTag("State.Dead") then return end
            local quickPlayer = GetGameValue("DropZoneQuickMode", 0) >= 1
                and asc.owner and asc.owner:IsValid() and asc.owner:HasTag("Player")
            asc:SetBase("Health", math.max(quickPlayer and 1 or 0, asc:GetBase("Health") - magnitude))
            asc:Emit("Damaged", magnitude, spec)
            if asc:Get("Health") <= 0 and not asc:HasTag("State.Dead") then
                asc:AddLooseTag("State.Dead")
                asc:Emit("Died", spec)
            end
        elseif attribute == "Healing" then
            if magnitude <= 0 or asc:HasTag("State.Dead") then return end
            asc:SetBase("Health", asc:GetBase("Health") + magnitude)
            asc:Emit("Healed", magnitude, spec)
        end
    end,
})

-- ---------- 이펙트 ----------

Combat.DamageEffect = Effect.Instant({
    name = "GE_Damage",
    assetTags = { "Effect.Damage" },
    applicationBlocked = { "State.Dead", "State.Invulnerable" },
    modifiers = {
        {
            attribute = "Damage",
            op = "Add",
            magnitude = function(spec)
                local amount = spec.setByCaller.Damage or 1
                local scale = spec.source and spec.source:Get("AttackPower", 1) or 1
                -- 메카가 때리면 받는 쪽 ASC의 mechaDamageTaken 배율을 곱한다 (EnemyCore: 잡몹 4, 보스 1)
                if spec.source and spec.source.isMecha then scale = scale * (spec.target.mechaDamageTaken or 1) end
                if spec.context.lethal then return spec.target:Get("Health") end
                return amount * scale
            end,
        },
    },
    cues = { "Cue.Hit" },
})

Combat.HealEffect = Effect.Instant({
    name = "GE_Heal",
    assetTags = { "Effect.Heal" },
    applicationBlocked = { "State.Dead" },
    modifiers = { { attribute = "Healing", op = "Add", magnitude = { setByCaller = "Amount", default = 0 } } },
    cues = { "Cue.Heal" },
})

-- 경직: setByCaller.Duration초 동안 State.Stunned. 슈퍼아머·죽음이면 안 걸린다
Combat.StunEffect = Effect.Duration({
    name = "GE_Stun",
    duration = { setByCaller = "Duration", default = 0.3 },
    grantedTags = { "State.Stunned" },
    applicationBlocked = { "State.SuperArmor", "State.Dead" },
})

-- 무적: setByCaller.Duration초 동안 State.Invulnerable
Combat.InvulnerableEffect = Effect.Duration({
    name = "GE_Invulnerable",
    duration = { setByCaller = "Duration", default = 0.5 },
    grantedTags = { "State.Invulnerable" },
})

-- 공격이 끊긴 뒤 잠시 멈춤: setByCaller.Duration초 동안 State.Recovering
Combat.RecoverEffect = Effect.Duration({
    name = "GE_Recover",
    duration = { setByCaller = "Duration", default = 0.5 },
    grantedTags = { "State.Recovering" },
    applicationBlocked = { "State.Dead" },
})

-- ---------- 주고받기 ----------

-- 피해를 준다. instigator는 때린 액터(없으면 nil), direction은 밀려날 방향(선택).
function Combat.ApplyDamage(instigator, target, amount, direction, hitPoint, lethal)
    if not target or not target:IsValid() then return false end
    amount = tonumber(amount) or 1
    if amount <= 0 then return false end
    if target:HasTag("MechaBarrier") then
        return DamageBarrier(instigator, target, amount, hitPoint)
    end
    if instigator and instigator:IsValid() then
        local barrier = instigator:GetProtectingMechaBarrier(target)
        if barrier and barrier:IsValid() then
            DamageBarrier(instigator, barrier, amount, hitPoint)
            return false -- No robot hit: do not apply stun/knockback or on-hit effects.
        end
    end
    local targetAsc = AbilitySystem.Find(target)
    if targetAsc then
        local sourceAsc = instigator and AbilitySystem.Find(instigator) or nil
        local spec = AbilitySystem.MakeSpec(Combat.DamageEffect, sourceAsc, {
            instigator = instigator,
            setByCaller = { Damage = amount },
            context = { direction = direction, hitPoint = hitPoint, lethal = lethal },
        })
        local before = targetAsc:Get("Health") or 0
        local applied = targetAsc:ApplyEffectSpec(spec) ~= nil
        -- 메카가 때렸으면 실제로 깎인 체력을 데미지 숫자로 띄운다 (메카가 아니면 바인딩이 무시)
        local lost = before - (targetAsc:Get("Health") or before)
        if lost > 0 and instigator and instigator:IsValid() then
            pcall(function()
                local at = (hitPoint or target.Location) + FVector(0, 0, 1.2)
                -- 보스는 표시값 10.7배, 모두 정수 부분만
                local shown = math.floor(lost * (target:HasTag("Boss") and 10.7 or 1.0))
                if shown < 1 then shown = 1 end
                instigator:AddMechaDamagePopup(at, shown, targetAsc:HasTag("State.Dead"))
            end)
        end
        return applied
    end
    return target:SendMessage("OnDamage", amount, instigator, direction) == true
end

function Combat.Heal(target, amount, instigator)
    local targetAsc = AbilitySystem.Find(target)
    if targetAsc then
        local spec = AbilitySystem.MakeSpec(Combat.HealEffect, instigator and AbilitySystem.Find(instigator) or nil, {
            instigator = instigator,
            setByCaller = { Amount = tonumber(amount) or 0 },
        })
        return targetAsc:ApplyEffectSpec(spec) ~= nil
    end
    return target:SendMessage("Heal", amount) == true
end

function Combat.IsAlive(actor)
    if not actor or not actor:IsValid() then return false end
    if actor:HasTag("MechaBarrier") then local _, _, hp = actor:GetMechaBarrierGeometry(); return hp > 0 end
    local asc = AbilitySystem.Find(actor)
    if asc then return not asc:HasTag("State.Dead") end
    return actor:SendMessage("IsDead") ~= true
end

-- ---------- 메시지 핸들러 ----------

-- 이 스크립트를 ASC의 주인으로 만든다. 부른 스크립트에 다음 전역 함수를 정의한다:
--   GetAbilitySystem()                    → ASC
--   OnDamage(amount, instigator, direction) → 예전 데미지 메시지를 GE_Damage로
--   IsDead()                              → State.Dead
--   Heal(amount)                          → GE_Heal
-- getAsc는 지금의 ASC를 돌려주는 함수 (리셋할 때 새로 만들어도 따라가도록).
-- require는 부른 스크립트의 environment에서 실행되므로 여기서 만든 전역 함수가 그 스크립트의 메시지 핸들러가 된다.
function Combat.InstallMessages(getAsc)
    function GetAbilitySystem()
        return getAsc()
    end

    function OnDamage(amount, instigator, direction)
        local asc = getAsc()
        if not asc then return nil end
        amount = tonumber(amount) or 1
        if amount <= 0 then return nil end
        local spec = AbilitySystem.MakeSpec(Combat.DamageEffect, instigator and AbilitySystem.Find(instigator) or nil, {
            instigator = instigator,
            setByCaller = { Damage = amount },
            context = { direction = direction },
        })
        return asc:ApplyEffectSpec(spec) and true or nil
    end

    function IsDead()
        local asc = getAsc()
        return asc ~= nil and asc:HasTag("State.Dead")
    end

    function Heal(amount)
        local asc = getAsc()
        if not asc then return nil end
        return asc:ApplyEffectToSelf(Combat.HealEffect, { setByCaller = { Amount = tonumber(amount) or 0 } }) and true or nil
    end
end

Combat.Tags = Tags
return Combat
