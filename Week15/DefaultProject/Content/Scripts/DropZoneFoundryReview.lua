local view = 0

function Tick()
    if IsKeyDown("ctrl") or not IsKeyPressed("V") then
        return
    end

    local nextView = (view + 1) % 3
    local target
    if nextView == 0 then
        target = GetPlayerPawn()
    elseif nextView == 1 then
        target = obj
    else
        target = GetActorByName("Foundry_ReactorReviewCamera")
    end

    if target and SetViewTargetWithBlend(target, 0.0) then
        view = nextView
    end
end
