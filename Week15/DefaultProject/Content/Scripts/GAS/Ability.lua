-- GAS: 게임플레이 어빌리티 정의와 실행 중인 인스턴스.
-- 어빌리티는 "할 수 있는 행동"이다 (공격, 스킬, 보스 패턴). 발동 조건·비용·쿨다운을 AbilitySystem이 검사한다.
--
--   local Slash = Ability.Define({
--       name = "PlayerSlash",
--       tags = { "Ability.Attack.Melee" },          -- 이 이름으로 TryActivate·Cancel한다
--       activationRequired = { ... },               -- 시전자가 이 태그를 모두 가져야 발동
--       activationBlocked = { "State.Stunned" },    -- 시전자가 이 중 하나라도 가지면 발동 안 됨
--       activationOwnedTags = { "State.Attacking" },-- 도는 동안 시전자에게 붙는 태그
--       blockAbilitiesWithTags = { ... },           -- 도는 동안 이 태그의 다른 어빌리티를 막는다
--       cancelAbilitiesWithTags = { ... },          -- 발동할 때 이 태그의 다른 어빌리티를 취소한다
--       cancelOnTags = { "State.Stunned" },         -- 시전자에게 이 태그가 붙으면 취소된다
--       cooldown = 0.5,                             -- 초, 또는 function(instance) → 초. Commit 때 쿨다운 이펙트를 건다
--       cooldownTags = { "Cooldown.Slash" },        -- 생략하면 "Cooldown." .. name
--       cost = { Stamina = 10 },                    -- Commit 때 깎는다. 모자라면 발동 안 됨
--       autoCommit = true,                          -- false면 OnActivate 안에서 self:Commit()을 직접 부른다
--       triggerEvents = { "Event.Hit" },            -- asc:SendEvent로 이 이벤트가 오면 저절로 발동 (payload가 인자로)
--       CanActivate = function(asc, ...) return true end,
--       OnActivate = function(self, ...) end,       -- TryActivate에 넘긴 인자가 그대로 온다
--       OnTick = function(self, dt) end,
--       OnEnd = function(self, cancelled) end,
--   })
--
-- 인스턴스(self)에서 쓰는 것:
--   self.asc, self.owner, self.def, self.elapsed(발동 뒤 지난 초), self.data(이번 발동 동안 쓰는 빈 테이블)
--   self:End() / self:Cancel()
--   self:Commit()                       비용·쿨다운 적용. 실패하면 false
--   self:Delay(seconds, fn)             seconds 뒤 fn(self). 어빌리티가 끝나면 불리지 않는다
--   self:AddOwnedTag(tag)               어빌리티가 끝날 때 저절로 떨어지는 태그
--   self:RemoveOwnedTag(tag)
--   self:ApplyEffectToSelf(def, opts)   opts.removeOnEnd = true면 어빌리티가 끝날 때 뗀다
--   self:ApplyEffectToTarget(actor, def, opts)

local Ability = {}

function Ability.Define(def)
    assert(type(def) == "table" and type(def.name) == "string", "Ability.Define: name is required")
    def.tags = def.tags or { "Ability." .. def.name }
    if def.autoCommit == nil then def.autoCommit = true end
    if def.cooldown and not def.cooldownTags then
        def.cooldownTags = { "Cooldown." .. def.name }
    end
    return def
end

-- ---------- 실행 중인 인스턴스 ----------

local Instance = {}
Instance.__index = Instance
Ability.Instance = Instance

function Ability.NewInstance(asc, def)
    return setmetatable({
        asc = asc,
        owner = asc.owner,
        def = def,
        elapsed = 0.0,
        data = {},
        active = true,
        committed = false,
        tasks = {},
        ownedTags = {},
        ownedEffects = {},
    }, Instance)
end

function Instance:IsActive()
    return self.active
end

function Instance:End()
    self.asc:EndAbility(self, false)
end

function Instance:Cancel()
    self.asc:EndAbility(self, true)
end

function Instance:Commit()
    if self.committed then return true end
    if not self.asc:CommitAbility(self) then return false end
    self.committed = true
    return true
end

function Instance:Delay(seconds, fn)
    self.tasks[#self.tasks + 1] = { at = self.elapsed + (seconds or 0.0), fn = fn }
end

function Instance:AddOwnedTag(tag)
    self.asc:AddLooseTag(tag)
    self.ownedTags[#self.ownedTags + 1] = tag
end

function Instance:RemoveOwnedTag(tag)
    for i = #self.ownedTags, 1, -1 do
        if self.ownedTags[i] == tag then
            table.remove(self.ownedTags, i)
            self.asc:RemoveLooseTag(tag)
            return
        end
    end
end

local function Track(self, handle, opts)
    if handle and type(handle) == "table" and opts and opts.removeOnEnd then
        self.ownedEffects[#self.ownedEffects + 1] = handle
    end
    return handle
end

function Instance:ApplyEffectToSelf(def, opts)
    return Track(self, self.asc:ApplyEffectToSelf(def, opts), opts)
end

function Instance:ApplyEffectToTarget(target, def, opts)
    return self.asc:ApplyEffectToTarget(target, def, opts)
end

-- AbilitySystem의 Tick에서 부른다
function Instance:Tick(dt)
    self.elapsed = self.elapsed + dt
    -- 실행할 때가 된 일을 먼저 골라낸 뒤 부른다 (안에서 Delay를 더 걸어도 안전하게)
    local due
    for i = #self.tasks, 1, -1 do
        local task = self.tasks[i]
        if self.elapsed >= task.at then
            due = due or {}
            table.insert(due, 1, task)
            table.remove(self.tasks, i)
        end
    end
    if due then
        table.sort(due, function(a, b) return a.at < b.at end)
        for _, task in ipairs(due) do
            if not self.active then return end
            task.fn(self)
        end
    end
    if self.active and self.def.OnTick then
        self.def.OnTick(self, dt)
    end
end

return Ability
