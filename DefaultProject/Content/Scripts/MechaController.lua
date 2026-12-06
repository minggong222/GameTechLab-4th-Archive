-- E: ground dash slash. Middle mouse: lock toggle; wheel scroll: cycle target.
local tuning = require("MechaTuning")
local pose = require("MechaPoseTuning")
local wasQuickBoostDown, wasSpaceDown, wasControlDown = false, false, false
local wasBarrierDown = false
local movementScale

local function ApplyMovementSpeed(scale)
    assert(obj:ApplyMovementTuning(tuning.Speed * scale, tuning.Acceleration * scale,
        tuning.Braking * scale, tuning.TurnRate))
    assert(obj:ApplyMechaFlightTuning(tuning.JumpSpeed,tuning.RiseAcceleration,tuning.MaxRiseSpeed,
        tuning.AirControl,tuning.AssaultSpeed * scale,tuning.AssaultAcceleration * scale,
        tuning.AssaultTurnRate,tuning.BrakeAcceleration))
    movementScale = scale
end

local function QuickMovementScale()
    return GetGameValue("DropZoneQuickMode", 0) >= 1 and 4.0 or 1.0
end

local function ApplyTuning()
    -- Existing editor binaries can keep running the legacy profile until rebuilt.
    if obj.SetAC6LocomotionEnabled then
        assert(obj:SetAC6LocomotionEnabled(pose.UseAC6Locomotion == true))
    else
        assert(pose.UseAC6Locomotion ~= true,"AC6 locomotion requires a rebuilt engine")
    end
    if obj.ApplyAC6CameraFraming then
        assert(obj:ApplyAC6CameraFraming(tuning.UseAC6CameraFraming == true,tuning.AC6CameraHeightOffset,tuning.AC6CameraExtraDistance))
    else
        assert(tuning.UseAC6CameraFraming ~= true,"AC6 camera framing requires a rebuilt engine")
    end
    assert(obj:ApplyMechaDefenseTuning(tuning.MaxHealth, tuning.BarrierHealth, tuning.BarrierRadius, tuning.BarrierDuration, tuning.BarrierCooldown))
    ApplyMovementSpeed(QuickMovementScale())
    local flight = tuning.IndependentAssaultFlight
    assert(obj:ApplyMechaEnergyTuning(tuning.MaxEnergy,
        flight and tuning.NewQuickBoostEnergy or tuning.QuickBoostEnergy,
        flight and tuning.NewRiseEnergyPerSecond or tuning.RiseEnergyPerSecond,
        flight and tuning.NewAssaultEnergyPerSecond or tuning.AssaultEnergyPerSecond,
        tuning.GroundEnergyRecovery,tuning.AirEnergyRecovery,tuning.EnergyRecoveryDelay))
    if obj.ConfigureAssaultFlight then
        assert(obj:ConfigureAssaultFlight(flight == true, tuning.AssaultGroundClearance,
            tuning.AssaultVerticalSpeed, tuning.AssaultVerticalAcceleration))
        assert(obj:ConfigureMechaBoostCosts(flight and tuning.AssaultStartEnergy or 0,
            flight and tuning.EmptyEnergyRecoveryDelay or -1))
    else
        assert(not flight, "Independent assault flight requires a rebuilt engine")
    end
    assert(obj:ApplyQuickBoostTuning(tuning.QuickBoostMultiplier,tuning.QuickBoostDuration,tuning.QuickBoostCooldown))
    assert(obj:SetMechaPoseResponse(pose.MoveLean, pose.LandingBend, pose.ResponseRate))
    assert(obj:SetMechaDirectionalPose(pose.SideLean,pose.StanceYaw,pose.BackBend))
    for name, angles in pairs(pose.Bones) do
        assert(obj:SetMechaPoseBoneOffset(name,FVector(angles[1],angles[2],angles[3])),name)
    end
    assert(obj:ApplyMechaAssaultCameraTuning(tuning.CameraAssaultStartFollow,tuning.CameraAssaultFollow,
        tuning.CameraAssaultStartTime,tuning.CameraAssaultForwardLag,tuning.CameraAssaultSideLag,
        tuning.CameraAssaultRoll,tuning.CameraAssaultEnter,tuning.CameraAssaultExit))
    assert(obj:ApplyCameraTuning(tuning.CameraDistance, tuning.CameraHeight, tuning.CameraFOV))
    if obj.ApplyBoostViewTuning then
        assert(obj:ApplyBoostViewTuning(tuning.CameraQuickBoostFOV, tuning.CameraAssaultLaunchFOV, tuning.CameraAssaultCruiseFOV,
            tuning.CameraQuickBoostBlur, tuning.CameraAssaultLaunchBlur, tuning.CameraAssaultCruiseBlur,
            tuning.CameraBoostViewAttack, tuning.CameraBoostViewRelease, tuning.CameraAssaultViewSettle))
    end
    assert(obj:ApplyCameraResponseTuning(tuning.CameraSlowFollow, tuning.CameraFastFollow,
        tuning.CameraForwardLag, tuning.CameraSideLag, tuning.CameraBackLag,
        tuning.CameraVerticalLag, tuning.CameraResponseBlend))
    assert(obj:ApplyMechaCameraMotionTuning(tuning.CameraRoll,tuning.CameraBoostRoll,
        tuning.CameraRollEnter,tuning.CameraRollExit,tuning.CameraAirVerticalFollow,
        tuning.CameraRiseLag,tuning.CameraFallLag))
end
function BeginPlay()
    ApplyTuning()
    wasBarrierDown = obj:IsMechaBarrierKeyDown()
    wasQuickBoostDown = obj:IsQuickBoostKeyDown()
    local actions = obj:ReadMechaActionInput()
    wasSpaceDown, wasControlDown = actions.x > 0, actions.y > 0
end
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
    local scale = QuickMovementScale()
    if scale ~= movementScale then ApplyMovementSpeed(scale) end
    -- 컷씬(CinematicActive) 중에는 이동·점프·돌진·부스트를 막는다. 키 상태는 계속 기록해 Space 건너뛰기가 점프로 이어지지 않게 한다
    if GetGameValue("CinematicActive", 0) > 0 then
        obj:SetMechaIntent(FVector(0, 0, 0), obj.Rotation.yaw)
        obj:SetMechaAscendHeld(false)
        if tuning.IndependentAssaultFlight then obj:SetAssaultDescentHeld(false) end
        if obj:IsMechaAssaulting() then obj:StopMechaAssault("컷씬") end
        local actions = obj:ReadMechaActionInput()
        wasSpaceDown, wasControlDown = actions.x > 0, actions.y > 0
        wasBarrierDown = obj:IsMechaBarrierKeyDown()
        wasQuickBoostDown = obj:IsQuickBoostKeyDown()
        return
    end
    local barrierDown = obj:IsMechaBarrierKeyDown()
    if barrierDown and not wasBarrierDown then
        -- GAS 어빌리티 MechaBarrier (Mecha/MechaGAS.lua). 그 스크립트가 없으면 C++로 바로 편다
        if obj:SendMessage("ActivateMechaBarrier") == nil then obj:TryDeployMechaBarrier() end
    end
    wasBarrierDown = barrierDown
    local forward, right, yaw = ReadMoveInput()
    -- 스킬 1·2·3 (Mecha/MechaGAS.lua). Shift+숫자는 개발자 구역 이동(DropZoneDeveloper)이라 건너뛴다
    if not IsKeyDown("shift") then
        for index = 1, 3 do
            if IsKeyPressed(tostring(index)) then obj:SendMessage("ActivateMechaSkill", index, yaw) end
        end
    end
    -- 스킬 동작 중에는 제자리에서 움직이지 않는다 (점프·돌진·퀵 부스트도 막는다)
    if obj.IsMechaSkillPosing and obj:IsMechaSkillPosing() then
        obj:SetMechaIntent(FVector(0, 0, 0), obj.Rotation.yaw)
        obj:SetMechaAscendHeld(false)
        local actions = obj:ReadMechaActionInput()
        wasSpaceDown, wasControlDown = actions.x > 0, actions.y > 0
        wasQuickBoostDown = obj:IsQuickBoostKeyDown()
        return
    end
    local move = BuildCameraRelativeMove(forward, right, yaw)
    obj:SetMechaIntent(move, yaw)
    local actions = obj:ReadMechaActionInput()
    local space, control = actions.x > 0, actions.y > 0
    if space and not wasSpaceDown and (not tuning.IndependentAssaultFlight or not obj:IsMechaAssaulting()) then
        if obj:IsMechaAssaulting() then obj:StopMechaAssault("상승 추진으로 전환") end
        if obj:IsOnGround() then obj:TryMechaJump() end
    end
    obj:SetMechaAscendHeld(space)
    if tuning.IndependentAssaultFlight then obj:SetAssaultDescentHeld(IsKeyDown("C")) end
    if control and not wasControlDown then
        if obj:IsMechaAssaulting() then obj:StopMechaAssault("입력으로 돌진 중단")
        else obj:TryMechaAssault() end
    end
    if actions.z > 0 and obj:IsMechaAssaulting() then obj:StopMechaAssault("후진 입력으로 돌진 중단") end
    wasSpaceDown, wasControlDown = space, control
    local down = obj:IsQuickBoostKeyDown()
    if down and not wasQuickBoostDown and forward * forward + right * right > 0.001 then
        obj:TryQuickBoost(move)
    end
    wasQuickBoostDown = down
end
