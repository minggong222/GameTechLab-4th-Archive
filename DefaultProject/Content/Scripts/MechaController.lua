local tuning = require("MechaTuning")
local function ApplyTuning()
    assert(obj:ApplyMovementTuning(tuning.Speed, tuning.Acceleration, tuning.Braking, tuning.TurnRate))
    assert(obj:ApplyCameraTuning(tuning.CameraDistance, tuning.CameraHeight, tuning.CameraFOV))
    assert(obj:ApplyCameraResponseTuning(tuning.CameraSlowFollow, tuning.CameraFastFollow,
        tuning.CameraForwardLag, tuning.CameraSideLag, tuning.CameraBackLag,
        tuning.CameraVerticalLag, tuning.CameraResponseBlend))
end
function BeginPlay() ApplyTuning() end
function OnReload() ApplyTuning() end
function ReadMoveInput()
    local input = obj:ReadMechaInput()
    local length = math.sqrt(input.x * input.x + input.y * input.y)
    local divisor = math.max(1, length)
    return input.x / divisor, input.y / divisor, input.z
end
function BuildCameraRelativeMove(forward, right, yaw)
    local angle = math.rad(yaw)
    return FVector(math.cos(angle) * forward - math.sin(angle) * right,
        math.sin(angle) * forward + math.cos(angle) * right, 0)
end
function Tick(dt)
    local forward, right, yaw = ReadMoveInput()
    obj:SetMechaIntent(BuildCameraRelativeMove(forward, right, yaw), yaw)
end
