-- GAS: 어트리뷰트 셋.
-- 어트리뷰트마다 기본값(Base)과 현재값(Current)이 있다.
--   즉시(Instant) 효과와 SetBase는 Base를 바꾼다 (체력이 깎이는 것).
--   지속(Duration/Infinite) 효과는 Modifier를 걸어 Current만 바꾸고, 효과가 끝나면 원래대로 돌아간다 (이동 속도 버프).
--   Current = Override가 있으면 그 값, 없으면 (Base + Add 합) × Multiply 곱. 그 뒤 min/max로 자른다.
--
-- 셋 정의:
--   Attributes.Define({
--       attributes = {
--           MaxHealth = { default = 10, min = 1 },
--           Health    = { default = 10, min = 0, max = "MaxHealth" },  -- max에 다른 어트리뷰트 이름을 쓸 수 있다
--           Damage    = { meta = true },   -- 저장하지 않는 값. 즉시 효과가 넣으면 PostExecute로만 전달된다
--       },
--       -- 즉시 효과가 어트리뷰트를 바꾼 뒤 불린다 (언리얼의 PostGameplayEffectExecute)
--       PostExecute = function(asc, attribute, magnitude, spec) end,
--   })

local Attributes = {}

function Attributes.Define(def)
    assert(type(def) == "table" and type(def.attributes) == "table", "Attributes.Define: attributes table required")
    return def
end

-- 기존 셋에 어트리뷰트를 더한 새 셋. PostExecute는 따로 주지 않으면 물려받는다.
function Attributes.Extend(base, extra, postExecute)
    local attributes = {}
    for name, info in pairs(base.attributes) do attributes[name] = info end
    for name, info in pairs(extra or {}) do attributes[name] = info end
    return Attributes.Define({ attributes = attributes, PostExecute = postExecute or base.PostExecute })
end

-- ---------- 인스턴스 ----------

local Set = {}
Set.__index = Set

-- onChanged(name, newValue, oldValue): Current가 바뀔 때마다 불린다
function Attributes.New(def, values, onChanged)
    local self = setmetatable({
        def = def,
        base = {},
        current = {},
        modifiers = {},   -- name → { { op, value, handle }, ... }
        clampedBy = {},   -- "MaxHealth" → { "Health" }: 이 값이 바뀌면 다시 잘라야 하는 어트리뷰트
        onChanged = onChanged,
    }, Set)
    values = values or {}
    for name, info in pairs(def.attributes) do
        if not info.meta then
            local v = values[name]
            if v == nil then v = info.default or 0 end
            self.base[name] = v
            self.modifiers[name] = {}
            for _, limit in ipairs({ info.min, info.max }) do
                if type(limit) == "string" then
                    self.clampedBy[limit] = self.clampedBy[limit] or {}
                    table.insert(self.clampedBy[limit], name)
                end
            end
        end
    end
    -- 한계값을 참조하는 어트리뷰트가 뒤에 계산되도록 두 번 돈다
    for name in pairs(self.base) do self.current[name] = self.base[name] end
    for name in pairs(self.base) do self:Recalculate(name, true) end
    return self
end

function Set:Has(name)
    return self.def.attributes[name] ~= nil
end

function Set:IsMeta(name)
    local info = self.def.attributes[name]
    return info ~= nil and info.meta == true
end

local function Limit(self, limit)
    if type(limit) == "string" then return self.current[limit] end
    return limit
end

local function Clamp(self, name, value)
    local info = self.def.attributes[name]
    local low, high = Limit(self, info.min), Limit(self, info.max)
    if low and value < low then value = low end
    if high and value > high then value = high end
    return value
end

function Set:Get(name, default)
    local v = self.current[name]
    if v == nil then return default end
    return v
end

function Set:GetBase(name, default)
    local v = self.base[name]
    if v == nil then return default end
    return v
end

-- Base를 바꾸고 Current를 다시 계산한다
function Set:SetBase(name, value)
    if self.base[name] == nil then
        print("[GAS] unknown attribute " .. tostring(name))
        return
    end
    self.base[name] = Clamp(self, name, value)
    self:Recalculate(name)
end

function Set:Recalculate(name, silent)
    local base = self.base[name]
    if base == nil then return end
    local add, multiply, override = 0.0, 1.0, nil
    for _, m in ipairs(self.modifiers[name]) do
        if m.op == "Add" then
            add = add + m.value
        elseif m.op == "Multiply" then
            multiply = multiply * m.value
        elseif m.op == "Override" then
            override = m.value
        end
    end
    local old = self.current[name]
    local value = override or (base + add) * multiply
    value = Clamp(self, name, value)
    self.current[name] = value

    -- 이 값을 한계로 쓰는 어트리뷰트를 다시 자른다 (MaxHealth가 줄면 Health도 줄인다)
    local dependents = self.clampedBy[name]
    if dependents then
        for _, other in ipairs(dependents) do
            self.base[other] = Clamp(self, other, self.base[other])
            self:Recalculate(other, silent)
        end
    end

    if not silent and old ~= value and self.onChanged then
        self.onChanged(name, value, old)
    end
end

-- 지속 효과의 Modifier. handle이 같은 것끼리 한 번에 뗀다
function Set:AddModifier(name, op, value, handle)
    local list = self.modifiers[name]
    if not list then
        print("[GAS] modifier on unknown attribute " .. tostring(name))
        return
    end
    list[#list + 1] = { op = op, value = value, handle = handle }
    self:Recalculate(name)
end

function Set:RemoveModifiers(handle)
    for name, list in pairs(self.modifiers) do
        local removed = false
        for i = #list, 1, -1 do
            if list[i].handle == handle then
                table.remove(list, i)
                removed = true
            end
        end
        if removed then self:Recalculate(name) end
    end
end

return Attributes
