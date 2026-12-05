local halfWidth = 2.8
local halfDepth = 1.25
local halfHeight = 3.3
local playerWasInside = false

function Tick()
    local player = GetPlayerPawn()
    if not player then
        playerWasInside = false
        return
    end

    local offset = player.Location - obj.Location
    local yaw = math.rad(obj.Rotation.yaw)
    local cosine = math.cos(yaw)
    local sine = math.sin(yaw)
    local across = offset.x * cosine + offset.y * sine
    local depth = -offset.x * sine + offset.y * cosine
    local inside = math.abs(across) <= halfWidth
        and math.abs(depth) <= halfDepth
        and math.abs(offset.z) <= halfHeight

    if inside and not playerWasInside then
        OpenLevel("DropZoneBoss")
    end
    playerWasInside = inside
end
