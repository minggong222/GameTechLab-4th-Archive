-- GAS: 게임플레이 이펙트 정의.
-- 이펙트는 "대상에게 무엇을 할지"를 적은 데이터다. 실제 적용은 AbilitySystem이 한다.
--
--   Effect.Instant  { ... }   한 번 실행하고 끝 (데미지, 회복). Modifier는 Base를 바꾼다
--   Effect.Duration { ... }   duration초 동안 유지 (경직, 무적, 쿨다운). Modifier는 Current만 바꾼다
--   Effect.Infinite { ... }   떼기 전까지 유지 (보스 2페이즈 버프)
--
-- 필드 (name 말고는 모두 선택):
--   name                  이펙트 이름. 같은 이펙트인지 판단할 때 쓰므로 겹치지 않게 짓는다
--   duration              초. 숫자, function(spec), 또는 { setByCaller = "Duration", default = 1 }
--   period                주기(초). 있으면 Modifier를 period마다 Base에 실행한다 (도트 데미지)
--   executeOnApply        period가 있을 때 적용 순간에도 한 번 실행할지 (기본 true)
--   modifiers             { { attribute = "Health", op = "Add"|"Multiply"|"Override", magnitude = 크기 }, ... }
--   grantedTags           유지되는 동안 대상에게 붙는 태그
--   assetTags             이펙트 자체의 분류 태그 (RemoveEffectsWithTags로 찾을 때)
--   applicationRequired   대상이 이 태그를 모두 가져야 적용된다
--   applicationBlocked    대상이 이 태그 중 하나라도 가지면 적용되지 않는다 (무적이면 데미지 X)
--   removeEffectsWithTags 적용될 때 assetTags나 grantedTags가 여기에 걸리는 이펙트를 뗀다
--   stackLimit            같은 이름 이펙트가 다시 들어오면 스택을 쌓는다 (Add Modifier는 스택 수만큼 곱해진다)
--   refreshOnStack        스택이 쌓일 때 남은 시간을 처음으로 돌릴지 (기본 true)
--   cues                  연출 태그 목록. 즉시 이펙트는 실행 때, 지속 이펙트는 붙을 때·떨어질 때 대상의 큐를 부른다
--
-- 크기(magnitude):
--   숫자                                   그대로
--   function(spec)                        spec을 보고 계산
--   { setByCaller = "Damage", default = 1 }  적용하는 쪽이 opts.setByCaller.Damage로 넘긴 값
--   { attribute = "AttackPower", from = "source"|"target", coefficient = 1, add = 0 }
--                                          시전자(또는 대상)의 어트리뷰트 × coefficient + add

local Effect = {}

local function Build(def, policy)
    assert(type(def) == "table" and type(def.name) == "string", "Effect: name is required")
    def.policy = policy
    def.modifiers = def.modifiers or {}
    if def.executeOnApply == nil then def.executeOnApply = true end
    if def.refreshOnStack == nil then def.refreshOnStack = true end
    return def
end

function Effect.Instant(def)
    return Build(def, "Instant")
end

function Effect.Duration(def)
    assert(def.duration ~= nil, "Effect.Duration: duration is required (" .. tostring(def.name) .. ")")
    return Build(def, "Duration")
end

function Effect.Infinite(def)
    return Build(def, "Infinite")
end

-- 크기 하나를 계산한다. spec.source / spec.target은 AbilitySystem (없을 수 있다)
function Effect.Evaluate(magnitude, spec)
    local kind = type(magnitude)
    if kind == "number" then return magnitude end
    if kind == "function" then return magnitude(spec) or 0 end
    if kind == "table" then
        if magnitude.setByCaller then
            local v = spec.setByCaller and spec.setByCaller[magnitude.setByCaller]
            if v == nil then v = magnitude.default or 0 end
            return v
        end
        if magnitude.attribute then
            local asc = magnitude.from == "target" and spec.target or spec.source
            local v = asc and asc:Get(magnitude.attribute, nil)
            if v == nil then v = magnitude.fallback or 0 end
            return v * (magnitude.coefficient or 1) + (magnitude.add or 0)
        end
    end
    return 0
end

return Effect
