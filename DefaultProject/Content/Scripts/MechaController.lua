local tuning = require("MechaTuning")
local pose = require("MechaPoseTuning")
local function ApplyTuning()
    assert(obj:SetMechaPoseResponse(pose.MoveLean, pose.LandingBend, pose.ResponseRate))
    assert(obj:SetMechaDirectionalPose(pose.SideLean,pose.StanceYaw,pose.BackBend))
    for name, angles in pairs(pose.Bones) do
        assert(obj:SetMechaPoseBoneOffset(name,FVector(angles[1],angles[2],angles[3])),name)
    end
    assert(obj:ApplyMovementTuning(tuning.Speed, tuning.Acceleration, tuning.Braking, tuning.TurnRate))
    assert(obj:ApplyCameraTuning(tuning.CameraDistance, tuning.CameraHeight, tuning.CameraFOV))
    assert(obj:ApplyCameraResponseTuning(tuning.CameraSlowFollow, tuning.CameraFastFollow,
        tuning.CameraForwardLag, tuning.CameraSideLag, tuning.CameraBackLag,
        tuning.CameraVerticalLag, tuning.CameraResponseBlend))
    assert(obj:ApplyMechaCameraMotionTuning(tuning.CameraRoll,tuning.CameraBoostRoll,
        tuning.CameraRollEnter,tuning.CameraRollExit,tuning.CameraAirVerticalFollow,
        tuning.CameraRiseLag,tuning.CameraFallLag))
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
