-- GAS: 게임플레이 태그 컨테이너.
-- 태그는 "State.Stunned"처럼 점으로 나눈 계층 이름이다. 부모 이름으로 물으면 자식도 걸린다:
--   tags:Add("State.Stunned") → tags:Has("State") == true, tags:Has("State.Stunned") == true
-- 같은 태그를 여러 효과가 붙일 수 있도록 개수를 센다. 하나가 떨어져도 다른 효과가 붙인 것은 남는다.
--
-- 이 프로젝트에서 쓰는 태그 (새로 만들 때 여기에 적어 둔다):
--   State.Dead          죽음. 피해·회복·어빌리티를 막는다
--   State.Invulnerable  무적. 피해를 막는다
--   State.Stunned       경직. 이동·어빌리티를 막고, 이 태그에 끊기는 어빌리티를 취소한다
--   State.SuperArmor    경직 면역 (보스 돌진 중)
--   State.Recovering    공격이 끊긴 뒤 잠시 멈춰 있는 상태
--   State.Attacking     공격 어빌리티가 도는 동안
--   State.Groggy        보스 기절(그로기) 중. 다른 패턴·페이즈 전환을 막는다
--   Ability.*           어빌리티 이름 (예: Ability.Attack.Melee)
--   Cooldown.*          쿨다운 효과가 붙이는 태그
--   Effect.*            효과 자체의 분류 (예: Effect.Damage)
--   Cue.*               연출 이름 (예: Cue.Hit)
--   Boss.Phase2         보스 2페이즈
--   Ability.Golem.*     골렘 보스 패턴 (Light.Combo / .Jab / .Sweep / .Stomp, Heavy.Slam / .Leap / .Spin / .Pound / .DoublePound / .Dash)
--   Boss.Charging       골렘이 멀리 있는 대상에게 뛰어가는 중 (GE_GolemCharge)
--   Ability.Golem.Heavy.AirGrab / .EmpRoar   전용 몽타주 대공 잡기 / EMP 포효
--   Ability.Golem.ShieldChannel             검기 전용 배리어 채널링
--   Cooldown.GolemAirGrab / Cooldown.GolemEmpRoar / Cooldown.GolemShieldChannel   신규 패턴 개별 쿨다운
--   Boss.ShieldChannel  배리어 패턴 도중. State.Invulnerable로 몸 피해 차단, 별도 돔 ASC가 HP 소유
--   State.MechaEmpDisabled  GE_GolemEmpDisruption 동안 EN 0 / 모든 부스트 봉쇄 (MechaGAS가 C++ 동기화)
--   Ability.Mecha.*     메카 어빌리티 (Melee / ChargeSlash / QuickBoost / Assault / Barrier / Landing / Skill1·2·3). Mecha/MechaGAS.lua
--   State.Barrier       메카 배리어가 펼쳐져 있는 동안
--   Event.Mecha.Landed  메카 착지 게임플레이 이벤트 (MechaLanding 발동)

local Tags = {}
Tags.__index = Tags

-- "A.B.C" → { "A", "A.B", "A.B.C" }
local expandCache = {}
local function Expand(tag)
    local cached = expandCache[tag]
    if cached then return cached end
    local list = {}
    local start = 1
    while true do
        local dot = string.find(tag, ".", start, true)
        if not dot then break end
        list[#list + 1] = string.sub(tag, 1, dot - 1)
        start = dot + 1
    end
    list[#list + 1] = tag
    expandCache[tag] = list
    return list
end
Tags.Expand = Expand

-- tag가 query와 같거나 query의 자식이면 true ("State.Stunned"는 "State"에 걸린다)
function Tags.Matches(tag, query)
    if tag == query then return true end
    return #tag > #query and string.sub(tag, 1, #query + 1) == query .. "."
end

-- 태그 목록(list) 중 하나라도 query에 걸리면 true
function Tags.ListMatches(list, query)
    if not list then return false end
    for _, tag in ipairs(list) do
        if Tags.Matches(tag, query) then return true end
    end
    return false
end

-- 문자열 하나나 nil도 목록으로 바꾼다
function Tags.List(value)
    if value == nil then return {} end
    if type(value) == "string" then return { value } end
    return value
end

function Tags.New(initial)
    local self = setmetatable({ explicit = {}, implicit = {} }, Tags)
    for _, tag in ipairs(Tags.List(initial)) do self:Add(tag) end
    return self
end

-- 개수를 늘린다. 0에서 처음 붙었으면 true
function Tags:Add(tag, count)
    count = count or 1
    local before = self.explicit[tag] or 0
    self.explicit[tag] = before + count
    for _, t in ipairs(Expand(tag)) do
        self.implicit[t] = (self.implicit[t] or 0) + count
    end
    return before == 0
end

-- 개수를 줄인다. 0이 되어 완전히 떨어졌으면 true
function Tags:Remove(tag, count)
    local before = self.explicit[tag] or 0
    if before == 0 then return false end
    count = math.min(count or 1, before)
    local after = before - count
    self.explicit[tag] = after > 0 and after or nil
    for _, t in ipairs(Expand(tag)) do
        local v = (self.implicit[t] or 0) - count
        self.implicit[t] = v > 0 and v or nil
    end
    return after == 0
end

-- 이 태그나 그 자식이 붙어 있으면 true
function Tags:Has(tag)
    return (self.implicit[tag] or 0) > 0
end

-- 정확히 이 태그가 붙어 있으면 true
function Tags:HasExact(tag)
    return (self.explicit[tag] or 0) > 0
end

-- 붙은 태그 중에 tag 자신이나 그 부모가 있으면 true.
-- "Ability.Attack"이 막혀 있으면 "Ability.Attack.Melee"도 막혔다고 볼 때 쓴다.
function Tags:Covers(tag)
    for _, t in ipairs(Expand(tag)) do
        if (self.explicit[t] or 0) > 0 then return true end
    end
    return false
end

function Tags:HasAny(list)
    if not list then return false end
    for _, tag in ipairs(Tags.List(list)) do
        if self:Has(tag) then return true end
    end
    return false
end

function Tags:HasAll(list)
    if not list then return true end
    for _, tag in ipairs(Tags.List(list)) do
        if not self:Has(tag) then return false end
    end
    return true
end

function Tags:Count(tag)
    return self.explicit[tag] or 0
end

-- 붙은 태그 이름을 정렬해서 돌려준다 (로그용)
function Tags:ToArray()
    local list = {}
    for tag in pairs(self.explicit) do list[#list + 1] = tag end
    table.sort(list)
    return list
end

function Tags:ToString()
    return "{" .. table.concat(self:ToArray(), ", ") .. "}"
end

return Tags
