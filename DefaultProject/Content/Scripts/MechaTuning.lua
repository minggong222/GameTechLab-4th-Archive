-- Movement uses cm/s and cm/s^2; camera distances use world metres.
return {
    Speed = 1200, Acceleration = 4800, Braking = 6000, TurnRate = 450,
    -- Follow rates are 1/s; smaller values produce more positional lag.
    CameraSlowFollow = 14, CameraFastFollow = 4, CameraResponseBlend = 6,
    -- Maximum camera-pivot lag in metres, measured in camera yaw axes.
    CameraForwardLag = 1.6, CameraSideLag = 1.1,
    CameraBackLag = 0.45, CameraVerticalLag = 0.18,
    CameraRoll = 2, CameraBoostRoll = 4,
    CameraRollEnter = 10, CameraRollExit = 6,
    CameraAirVerticalFollow = 6, CameraRiseLag = 0.8, CameraFallLag = 0.5,
    CameraDistance = 3.8, CameraHeight = 2.5, CameraFOV = 75,
}
