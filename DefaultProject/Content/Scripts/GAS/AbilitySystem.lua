-- GAS: 어빌리티 시스템 컴포넌트 (ASC).
-- 액터 하나에 하나. 태그·어트리뷰트·적용 중인 이펙트·받은 어빌리티를 들고, Tick에서 시간을 돌린다.
--
-- 만들기 (그 액터의 "주인" 스크립트에서 한 번):
--   local AbilitySystem = require("GAS/AbilitySystem")
--   asc = AbilitySystem.New(obj, { attributeSet = Combat.Set, values = { MaxHealth = 10, Health = 10 } })
--   function GetAbilitySystem() return asc end   -- 다른 스크립트·액터가 찾을 수 있게 (Combat.InstallMessages가 해 준다)
--   function Tick(dt) asc:Tick(dt) end
--
-- 다른 스크립트·액터에서 찾기:
--   local targetAsc = AbilitySystem.Find(actor)   -- actor:SendMessage("GetAbilitySystem"). 없으면 nil
--   모든 스크립트가 Lua 상태 하나를 같이 쓰므로 받은 테이블을 그대로 부르면 된다.
--
-- 이벤트 (asc:On(name, fn) → 떼는 함수를 돌려준다):
--   AttributeChanged(name, new, old)   TagAdded(tag)   TagRemoved(tag)
--   EffectApplied(spec, handle)        EffectRemoved(handle)   EffectExecuted(spec)
--   AbilityActivated(instance)         AbilityEnded(instance, cancelled)
--   GameplayEvent(tag, payload)
--   어트리뷰트 셋이 보내는 것 (Combat.Set): Damaged(amount, spec), Died(spec), Healed(amount, spec)
--
-- 큐 (연출): asc:RegisterCue("Cue.Hit", function(spec, event) ... end)
--   이펙트의 cues에 적힌 태그로 불린다. event는 "Execute"(즉시) / "Add" / "Remove"(지속).
--   핸들러 태그의 자식도 걸린다 ("Cue.Hit" 핸들러는 "Cue.Hit.Heavy"에도 불린다).

local Tags = require("GAS/Tags")
local Attributes = require("GAS/Attributes")
local Effect = require("GAS/Effect")
local Ability = require("GAS/Ability")

local AbilitySystem = {}
AbilitySystem.DEBUG = false

local ASC = {}
ASC.__index = ASC
AbilitySystem.Class = ASC

local EMPTY_SET = Attributes.Define({ attributes = {} })

local function Copy(list)
    local result = {}
    for i, v in ipairs(list) do result[i] = v end
    return result
end

local function SafeCall(asc, what, fn, ...)
    local ok, err = pcall(fn, ...)
    if not ok then
        print("[GAS] " .. asc.name .. " " .. what .. " error: " .. tostring(err))
    end
    return ok, err
end

function AbilitySystem.New(owner, options)
    options = options or {}
    local self = setmetatable({
        isAbilitySystem = true,
        owner = owner,
        name = options.name or (owner and owner.Name) or "?",
        tags = Tags.New(),
        looseFlags = {},
        blockedAbilityTags = Tags.New(),
        effects = {},
        granted = {},
        active = {},
        listeners = {},
        cues = {},
        nextId = 0,
    }, ASC)
    self.attributeSet = options.attributeSet or EMPTY_SET
    self.attributes = Attributes.New(self.attributeSet, options.values, function(name, new, old)
        self:Emit("AttributeChanged", name, new, old)
    end)
    for _, tag in ipairs(Tags.List(options.tags)) do self:AddLooseTag(tag) end
    for _, def in ipairs(options.abilities or {}) do self:GiveAbility(def) end
    return self
end

-- 액터의 ASC를 찾는다. 이미 ASC를 넘기면 그대로 돌려준다.
function AbilitySystem.Find(actor)
    if actor == nil then return nil end
    if type(actor) == "table" and actor.isAbilitySystem then return actor end
    if not actor:IsValid() then return nil end
    local asc = actor:SendMessage("GetAbilitySystem")
    if type(asc) == "table" and asc.isAbilitySystem then return asc end
    return nil
end

function ASC:Log(message)
    if AbilitySystem.DEBUG then print("[GAS] " .. self.name .. " " .. message) end
end

-- ---------- 이벤트 ----------

function ASC:On(event, fn)
    local list = self.listeners[event]
    if not list then
        list = {}
        self.listeners[event] = list
    end
    list[#list + 1] = fn
    return function()
        for i = #list, 1, -1 do
            if list[i] == fn then table.remove(list, i) end
        end
    end
end

function ASC:Emit(event, ...)
    local list = self.listeners[event]
    if not list then return end
    for _, fn in ipairs(Copy(list)) do
        SafeCall(self, "listener " .. event, fn, ...)
    end
end

-- ---------- 어트리뷰트 ----------

function ASC:Get(name, default)
    return self.attributes:Get(name, default)
end

function ASC:GetBase(name, default)
    return self.attributes:GetBase(name, default)
end

function ASC:SetBase(name, value)
    self.attributes:SetBase(name, value)
end

function ASC:HasAttribute(name)
    return self.attributes:Has(name)
end

-- ---------- 태그 ----------

function ASC:HasTag(tag) return self.tags:Has(tag) end
function ASC:HasAnyTags(list) return self.tags:HasAny(list) end
function ASC:HasAllTags(list) return self.tags:HasAll(list) end

function ASC:AddTag(tag, count)
    if self.tags:Add(tag, count) then
        self:Log("+tag " .. tag)
        self:Emit("TagAdded", tag)
        -- 이 태그에 끊기는 어빌리티를 취소한다
        for _, instance in ipairs(Copy(self.active)) do
            if instance.active then
                for _, query in ipairs(instance.def.cancelOnTags or {}) do
                    if Tags.Matches(tag, query) then
                        self:Log("cancel " .. instance.def.name .. " by " .. tag)
                        self:EndAbility(instance, true)
                        break
                    end
                end
            end
        end
    end
end

function ASC:RemoveTag(tag, count)
    if self.tags:Remove(tag, count) then
        self:Log("-tag " .. tag)
        self:Emit("TagRemoved", tag)
    end
end

-- 이펙트 없이 직접 붙이는 태그. 붙인 만큼 떼야 한다
function ASC:AddLooseTag(tag) self:AddTag(tag, 1) end
function ASC:RemoveLooseTag(tag) self:RemoveTag(tag, 1) end

-- 켜고 끄는 태그 (여러 번 켜도 하나만 붙는다)
function ASC:SetLooseTag(tag, on)
    on = on and true or false
    if (self.looseFlags[tag] or false) == on then return end
    self.looseFlags[tag] = on or nil
    if on then self:AddTag(tag, 1) else self:RemoveTag(tag, 1) end
end

-- ---------- 이펙트 ----------

-- source: 시전자 ASC (없을 수 있다). opts = { setByCaller = {...}, context = {...}, instigator = actor, level = 1 }
function AbilitySystem.MakeSpec(def, source, opts)
    opts = opts or {}
    local context = opts.context or {}
    local instigator = opts.instigator or context.instigator or (source and source.owner) or nil
    context.instigator = instigator
    return {
        def = def,
        source = source,
        instigator = instigator,
        level = opts.level or 1,
        setByCaller = opts.setByCaller or {},
        context = context,
    }
end

function ASC:MakeSpec(def, opts)
    return AbilitySystem.MakeSpec(def, self, opts)
end

function ASC:ApplyEffectToSelf(def, opts)
    return self:ApplyEffectSpec(self:MakeSpec(def, opts))
end

-- target: 액터나 ASC. 대상에 ASC가 없으면 nil
function ASC:ApplyEffectToTarget(target, def, opts)
    local targetAsc = AbilitySystem.Find(target)
    if not targetAsc then return nil end
    return targetAsc:ApplyEffectSpec(self:MakeSpec(def, opts))
end

local function ApplyModifiers(self, handle)
    local spec = handle.spec
    for _, mod in ipairs(handle.def.modifiers) do
        local name = mod.attribute
        if self.attributes:IsMeta(name) then
            print("[GAS] " .. handle.def.name .. ": meta attribute " .. name .. " needs an Instant effect")
        elseif self.attributes:Has(name) then
            local op = mod.op or "Add"
            local value = Effect.Evaluate(mod.magnitude, spec)
            if op == "Add" then value = value * handle.stacks end
            self.attributes:AddModifier(name, op, value, handle.id)
        end
    end
end

-- 즉시 실행: Modifier로 Base를 바꾸고 어트리뷰트 셋의 PostExecute를 부른다
function ASC:ExecuteSpec(spec)
    local executed = {}
    for _, mod in ipairs(spec.def.modifiers) do
        local name = mod.attribute
        local value = Effect.Evaluate(mod.magnitude, spec)
        if self.attributes:IsMeta(name) then
            executed[#executed + 1] = { attribute = name, magnitude = value }
        elseif self.attributes:Has(name) then
            local op = mod.op or "Add"
            local base = self.attributes:GetBase(name)
            local new
            if op == "Add" then
                new = base + value
            elseif op == "Multiply" then
                new = base * value
            else
                new = value
            end
            self.attributes:SetBase(name, new)
            executed[#executed + 1] = { attribute = name, magnitude = value }
        end
    end
    spec.executed = executed
    spec.magnitude = executed[1] and executed[1].magnitude or 0
    local post = self.attributeSet.PostExecute
    if post then
        for _, e in ipairs(executed) do
            SafeCall(self, "PostExecute " .. e.attribute, post, self, e.attribute, e.magnitude, spec)
        end
    end
    self:Emit("EffectExecuted", spec)
end

-- 적용되면 즉시 이펙트는 true, 지속 이펙트는 핸들을 돌려준다. 막히면 nil
function ASC:ApplyEffectSpec(spec)
    local def = spec.def
    spec.target = self
    if def.applicationRequired and not self.tags:HasAll(def.applicationRequired) then return nil end
    if def.applicationBlocked and self.tags:HasAny(def.applicationBlocked) then
        self:Log(def.name .. " blocked")
        return nil
    end
    if def.removeEffectsWithTags then self:RemoveEffectsWithTags(def.removeEffectsWithTags) end

    if def.policy == "Instant" then
        self:Log("execute " .. def.name)
        self:ExecuteSpec(spec)
        self:InvokeCues(def.cues, "Execute", spec)
        self:Emit("EffectApplied", spec, nil)
        return true
    end

    if def.stackLimit then
        local existing = self:FindEffect(def.name)
        if existing then
            if existing.stacks < def.stackLimit then
                existing.stacks = existing.stacks + 1
                if not def.period then
                    self.attributes:RemoveModifiers(existing.id)
                    ApplyModifiers(self, existing)
                end
            end
            if def.refreshOnStack then existing.remaining = existing.duration end
            self:Log(def.name .. " stacks " .. existing.stacks)
            return existing
        end
    end

    local duration = math.huge
    if def.policy == "Duration" then
        duration = Effect.Evaluate(def.duration, spec)
        if duration <= 0.0 then return nil end
    end
    self.nextId = self.nextId + 1
    local handle = {
        id = self.nextId,
        def = def,
        spec = spec,
        duration = duration,
        remaining = duration,
        stacks = 1,
        periodTimer = def.period,
        active = true,
    }
    self.effects[#self.effects + 1] = handle
    self:Log("apply " .. def.name .. (def.policy == "Duration" and string.format(" (%.2fs)", duration) or ""))

    for _, tag in ipairs(def.grantedTags or {}) do
        self:AddTag(tag)
    end
    if not handle.active then return handle end -- 태그 반응으로 곧바로 떨어졌다
    if def.period then
        if def.executeOnApply then self:ExecuteSpec(spec) end
    else
        ApplyModifiers(self, handle)
    end
    self:InvokeCues(def.cues, "Add", spec)
    self:Emit("EffectApplied", spec, handle)
    return handle
end

function ASC:RemoveEffect(handle)
    if not handle or type(handle) ~= "table" or not handle.active then return false end
    handle.active = false
    for i = #self.effects, 1, -1 do
        if self.effects[i] == handle then table.remove(self.effects, i) end
    end
    self.attributes:RemoveModifiers(handle.id)
    for _, tag in ipairs(handle.def.grantedTags or {}) do
        self:RemoveTag(tag)
    end
    self:Log("remove " .. handle.def.name)
    self:InvokeCues(handle.def.cues, "Remove", handle.spec)
    self:Emit("EffectRemoved", handle)
    return true
end

local function EffectMatches(handle, query)
    return Tags.ListMatches(handle.def.assetTags, query) or Tags.ListMatches(handle.def.grantedTags, query)
end

-- assetTags나 grantedTags가 tags 중 하나에 걸리는 이펙트를 모두 뗀다. 뗀 개수를 돌려준다
function ASC:RemoveEffectsWithTags(tags)
    local count = 0
    for _, handle in ipairs(Copy(self.effects)) do
        for _, query in ipairs(Tags.List(tags)) do
            if EffectMatches(handle, query) then
                if self:RemoveEffect(handle) then count = count + 1 end
                break
            end
        end
    end
    return count
end

function ASC:RemoveEffectsByName(name)
    local count = 0
    for _, handle in ipairs(Copy(self.effects)) do
        if handle.def.name == name and self:RemoveEffect(handle) then count = count + 1 end
    end
    return count
end

function ASC:RemoveAllEffects()
    for _, handle in ipairs(Copy(self.effects)) do self:RemoveEffect(handle) end
end

function ASC:FindEffect(name)
    for _, handle in ipairs(self.effects) do
        if handle.def.name == name then return handle end
    end
    return nil
end

function ASC:HasEffect(name)
    return self:FindEffect(name) ~= nil
end

-- tag에 걸리는 이펙트 중 가장 오래 남은 시간 (없으면 0)
function ASC:GetTimeRemaining(tag)
    local best = 0.0
    for _, handle in ipairs(self.effects) do
        if EffectMatches(handle, tag) and handle.remaining > best then best = handle.remaining end
    end
    return best
end

-- ---------- 큐 (연출) ----------

function ASC:RegisterCue(tag, fn)
    local list = self.cues[tag]
    if not list then
        list = {}
        self.cues[tag] = list
    end
    list[#list + 1] = fn
end

function ASC:ExecuteCue(cue, event, params)
    for key, handlers in pairs(self.cues) do
        if Tags.Matches(cue, key) then
            for _, fn in ipairs(handlers) do
                SafeCall(self, "cue " .. cue, fn, params or {}, event or "Execute")
            end
        end
    end
end

function ASC:InvokeCues(list, event, spec)
    if not list then return end
    for _, cue in ipairs(list) do self:ExecuteCue(cue, event, spec) end
end

-- ---------- 어빌리티 ----------

function ASC:GiveAbility(def)
    for i, granted in ipairs(self.granted) do
        if granted.name == def.name then
            self.granted[i] = def
            return def
        end
    end
    self.granted[#self.granted + 1] = def
    return def
end

local function DefMatches(def, query)
    return def.name == query or Tags.ListMatches(def.tags, query)
end

function ASC:RemoveAbility(query)
    self:CancelAbilities({ query })
    for i = #self.granted, 1, -1 do
        if DefMatches(self.granted[i], query) then table.remove(self.granted, i) end
    end
end

function ASC:HasAbility(query)
    for _, def in ipairs(self.granted) do
        if DefMatches(def, query) then return true end
    end
    return false
end

function ASC:GetActiveAbility(query)
    for _, instance in ipairs(self.active) do
        if instance.active and DefMatches(instance.def, query) then return instance end
    end
    return nil
end

function ASC:IsAbilityActive(query)
    return self:GetActiveAbility(query) ~= nil
end

function ASC:IsAnyAbilityActive()
    return #self.active > 0
end

-- 발동할 수 있으면 true, 아니면 false와 이유
function ASC:CanActivate(def, ...)
    if self:GetActiveAbility(def.name) then return false, "already active" end
    if def.activationRequired and not self.tags:HasAll(def.activationRequired) then return false, "missing tags" end
    if def.activationBlocked and self.tags:HasAny(def.activationBlocked) then return false, "blocked by tag" end
    for _, tag in ipairs(def.tags) do
        if self.blockedAbilityTags:Covers(tag) then return false, "blocked by ability" end
    end
    if def.cooldownTags and self.tags:HasAny(def.cooldownTags) then return false, "cooldown" end
    if def.cost then
        for attribute, amount in pairs(def.cost) do
            if self:Get(attribute, 0) < amount then return false, "cost" end
        end
    end
    if def.CanActivate then
        local ok, result = pcall(def.CanActivate, self, ...)
        if not ok then
            print("[GAS] " .. self.name .. " CanActivate " .. def.name .. " error: " .. tostring(result))
            return false, "error"
        end
        if not result then return false, "custom" end
    end
    return true
end

-- 이름이나 태그로 받은 어빌리티를 찾아 발동한다. 처음 발동된 인스턴스를 돌려준다 (실패하면 nil)
function ASC:TryActivate(query, ...)
    for _, def in ipairs(self.granted) do
        if DefMatches(def, query) and self:CanActivate(def, ...) then
            local instance = self:ActivateAbility(def, ...)
            if instance then return instance end
        end
    end
    return nil
end

-- 조건 검사 없이 발동한다 (TryActivate가 검사한 뒤 부른다)
function ASC:ActivateAbility(def, ...)
    local instance = Ability.NewInstance(self, def)
    if def.cancelAbilitiesWithTags then self:CancelAbilities(def.cancelAbilitiesWithTags, instance) end
    self.active[#self.active + 1] = instance
    self:Log("activate " .. def.name)
    for _, tag in ipairs(def.activationOwnedTags or {}) do instance:AddOwnedTag(tag) end
    for _, tag in ipairs(def.blockAbilitiesWithTags or {}) do self.blockedAbilityTags:Add(tag) end
    if def.autoCommit and not instance:Commit() then
        self:EndAbility(instance, true)
        return nil
    end
    self:Emit("AbilityActivated", instance)
    if def.OnActivate and instance.active then
        local ok = SafeCall(self, "OnActivate " .. def.name, def.OnActivate, instance, ...)
        if not ok then
            self:EndAbility(instance, true)
            return nil
        end
    end
    return instance
end

function ASC:EndAbility(instance, cancelled)
    if not instance or not instance.active then return end
    instance.active = false
    for i = #self.active, 1, -1 do
        if self.active[i] == instance then table.remove(self.active, i) end
    end
    local def = instance.def
    self:Log((cancelled and "cancel " or "end ") .. def.name)
    for _, tag in ipairs(instance.ownedTags) do self:RemoveLooseTag(tag) end
    instance.ownedTags = {}
    for _, tag in ipairs(def.blockAbilitiesWithTags or {}) do self.blockedAbilityTags:Remove(tag) end
    for _, handle in ipairs(instance.ownedEffects) do self:RemoveEffect(handle) end
    instance.ownedEffects = {}
    instance.tasks = {}
    if def.OnEnd then SafeCall(self, "OnEnd " .. def.name, def.OnEnd, instance, cancelled and true or false) end
    self:Emit("AbilityEnded", instance, cancelled and true or false)
end

-- tags 중 하나에 걸리는 실행 중인 어빌리티를 취소한다 (except는 빼고)
function ASC:CancelAbilities(tags, except)
    for _, instance in ipairs(Copy(self.active)) do
        if instance ~= except and instance.active then
            for _, query in ipairs(Tags.List(tags)) do
                if DefMatches(instance.def, query) then
                    self:EndAbility(instance, true)
                    break
                end
            end
        end
    end
end

function ASC:CancelAllAbilities()
    for _, instance in ipairs(Copy(self.active)) do self:EndAbility(instance, true) end
end

-- 비용을 깎고 쿨다운을 건다
function ASC:CommitAbility(instance)
    local def = instance.def
    if def.cost then
        for attribute, amount in pairs(def.cost) do
            if self:Get(attribute, 0) < amount then return false end
        end
        for attribute, amount in pairs(def.cost) do
            self:SetBase(attribute, self:GetBase(attribute) - amount)
        end
    end
    if def.cooldown then
        local duration = def.cooldown
        if type(duration) == "function" then duration = duration(instance) or 0.0 end
        self:ApplyCooldown(def, duration)
    end
    return true
end

local function CooldownEffect(def)
    if not def.cooldownEffect then
        def.cooldownEffect = Effect.Duration({
            name = "Cooldown." .. def.name,
            duration = { setByCaller = "Duration", default = 0.0 },
            grantedTags = def.cooldownTags,
            assetTags = { "Effect.Cooldown" },
        })
    end
    return def.cooldownEffect
end

-- 어빌리티 정의에 duration초 쿨다운을 건다 (이미 있으면 새로 건다)
function ASC:ApplyCooldown(def, duration)
    if not def.cooldownTags or not duration or duration <= 0.0 then return nil end
    local effect = CooldownEffect(def)
    self:RemoveEffectsByName(effect.name)
    return self:ApplyEffectToSelf(effect, { setByCaller = { Duration = duration } })
end

-- 이름이나 태그로 받은 어빌리티에 쿨다운을 건다 (시작하자마자 바로 쏘지 않게 할 때 등)
function ASC:StartCooldown(query, duration)
    for _, def in ipairs(self.granted) do
        if DefMatches(def, query) then self:ApplyCooldown(def, duration) end
    end
end

function ASC:GetCooldownRemaining(query)
    local best = 0.0
    for _, def in ipairs(self.granted) do
        if DefMatches(def, query) and def.cooldownTags then
            for _, tag in ipairs(def.cooldownTags) do
                best = math.max(best, self:GetTimeRemaining(tag))
            end
        end
    end
    return best
end

-- 게임플레이 이벤트: triggerEvents에 걸리는 어빌리티를 발동하고 GameplayEvent를 알린다
function ASC:SendEvent(tag, payload)
    self:Emit("GameplayEvent", tag, payload)
    for _, def in ipairs(Copy(self.granted)) do
        if def.triggerEvents then
            for _, query in ipairs(def.triggerEvents) do
                if Tags.Matches(tag, query) then
                    if self:CanActivate(def, payload) then self:ActivateAbility(def, payload) end
                    break
                end
            end
        end
    end
end

-- ---------- 시간 ----------

function ASC:Tick(dt)
    for _, handle in ipairs(Copy(self.effects)) do
        if handle.active and handle.def.period then
            handle.periodTimer = handle.periodTimer - dt
            while handle.active and handle.periodTimer <= 0.0 do
                handle.periodTimer = handle.periodTimer + handle.def.period
                self:ExecuteSpec(handle.spec)
                self:InvokeCues(handle.def.cues, "Execute", handle.spec)
            end
        end
        if handle.active and handle.def.policy == "Duration" then
            handle.remaining = handle.remaining - dt
            if handle.remaining <= 0.0 then self:RemoveEffect(handle) end
        end
    end
    for _, instance in ipairs(Copy(self.active)) do
        if instance.active then
            local ok = SafeCall(self, "Tick " .. instance.def.name, instance.Tick, instance, dt)
            if not ok then self:EndAbility(instance, true) end
        end
    end
end

-- ---------- 디버그 ----------

function ASC:Describe()
    local attributes = {}
    for name in pairs(self.attributes.current) do attributes[#attributes + 1] = name end
    table.sort(attributes)
    local parts = {}
    for _, name in ipairs(attributes) do
        parts[#parts + 1] = string.format("%s=%g", name, self.attributes.current[name])
    end
    local effects, abilities = {}, {}
    for _, handle in ipairs(self.effects) do effects[#effects + 1] = handle.def.name end
    for _, instance in ipairs(self.active) do abilities[#abilities + 1] = instance.def.name end
    return string.format("%s [%s] tags%s effects{%s} active{%s}", self.name, table.concat(parts, " "),
        self.tags:ToString(), table.concat(effects, ", "), table.concat(abilities, ", "))
end

return AbilitySystem
