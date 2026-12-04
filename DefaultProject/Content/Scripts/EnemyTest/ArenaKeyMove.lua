-- 테스트 아레나 전용 키보드 이동: WASD 또는 방향키로 걷는다 (내비메시가 없어도 된다).
-- 카메라가 +X를 보고 있으므로 W = +X(화면 위), D = +Y(화면 오른쪽).
-- CharacterMovement의 bOrientRotationToMovement가 켜져 있어 몸은 이동 방향으로 돈다.

local function Axis(positive, negative)
    local v = 0.0
    for _, k in ipairs(positive) do if IsKeyDown(k) then v = v + 1.0 break end end
    for _, k in ipairs(negative) do if IsKeyDown(k) then v = v - 1.0 break end end
    return v
end

function Tick(dt)
    if obj:SendMessage("IsDead") == true then return end
    local forward = Axis({ "W", "up" }, { "S", "down" })
    local right = Axis({ "D", "right" }, { "A", "left" })
    if forward == 0.0 and right == 0.0 then return end
    local direction = FVector(forward, right, 0.0):Normalize()
    obj:AddMovementInput(direction, 1.0)
end
