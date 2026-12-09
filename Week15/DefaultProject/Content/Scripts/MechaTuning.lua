-- Movement uses cm/s and cm/s^2; camera distances use world metres.
return {
    IndependentAssaultFlight = true,
    -- Preview values in metres, m/s, m/s² and EN points (capacity 100).
    AssaultGroundClearance = 0.8, AssaultVerticalSpeed = 5, AssaultVerticalAcceleration = 16,
    AssaultStartEnergy = 5, NewAssaultEnergyPerSecond = 13,
    NewRiseEnergyPerSecond = 22.5, NewQuickBoostEnergy = 19.5, EmptyEnergyRecoveryDelay = 2.2,
    UseAC6CameraFraming = true,
    AC6CameraHeightOffset = -1.2, AC6CameraExtraDistance = 0.6,
    MaxHealth = 1000,
    BarrierHealth = 600,
    BarrierRadius = 6,
    BarrierDuration = 8,
    BarrierCooldown = 12,
    QuickBoostMultiplier = 2.5, QuickBoostDuration = 0.3, QuickBoostCooldown = 0.5,
    -- Flight speeds/accelerations are world metres, seconds, degrees.
    JumpSpeed = 6.5, RiseAcceleration = 22, MaxRiseSpeed = 10, AirControl = 0.6,
    AssaultSpeed = 36, AssaultAcceleration = 90, AssaultTurnRate = 90, BrakeAcceleration = 80,
    MaxEnergy = 100, QuickBoostEnergy = 18, RiseEnergyPerSecond = 18, AssaultEnergyPerSecond = 24,
    GroundEnergyRecovery = 40, AirEnergyRecovery = 8, EnergyRecoveryDelay = 1,
    Speed = 1200, Acceleration = 4800, Braking = 6000, TurnRate = 450,
    -- Follow rates are 1/s; smaller values produce more positional lag.
    CameraSlowFollow = 14, CameraFastFollow = 4, CameraResponseBlend = 6,
    -- Maximum camera-pivot lag in metres, measured in camera yaw axes.
    CameraForwardLag = 1.6, CameraSideLag = 1.1,
    CameraBackLag = 0.45, CameraVerticalLag = 0.18,
    CameraRoll = 2, CameraBoostRoll = 4,
    CameraRollEnter = 10, CameraRollExit = 6,
    CameraAirVerticalFollow = 6, CameraRiseLag = 0.8, CameraFallLag = 0.5,
    -- Assault launch lag, lateral framing and turn/acceleration bank.
    CameraAssaultStartFollow = 1.8, CameraAssaultFollow = 4.5, CameraAssaultStartTime = 0.22,
    CameraAssaultForwardLag = 2.0, CameraAssaultSideLag = 1.5, CameraAssaultRoll = 5,
    CameraAssaultEnter = 10, CameraAssaultExit = 4,
    CameraDistance = 3.8, CameraHeight = 2.5, CameraFOV = 75,
    -- Additive FOV in degrees, blur strength in screen units, and response times in seconds.
    CameraQuickBoostFOV = 9, CameraAssaultLaunchFOV = 11, CameraAssaultCruiseFOV = 6,
    CameraQuickBoostBlur = 0.055, CameraAssaultLaunchBlur = 0.045, CameraAssaultCruiseBlur = 0.016,
    CameraBoostViewAttack = 0.08, CameraBoostViewRelease = 0.25, CameraAssaultViewSettle = 0.32,
}
