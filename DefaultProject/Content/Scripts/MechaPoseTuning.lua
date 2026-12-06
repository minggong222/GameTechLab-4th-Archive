-- Degrees around the parent bone's mathematical X/Y/Z axes, relative to bind pose.
return {
    UseAC6Locomotion = true, -- Enable only after reviewing the staged GIF preview.
    MoveLean = 6, LandingBend = 14, ResponseRate = 10,
    SideLean = 1, StanceYaw = 25, BackBend = 5,
    Bones = {
        AL_LeftArm = {0,-70,0}, AR_RightArm = {0,70,0},
        AL_LeftForeArm = {0,0,25}, AR_RightForeArm = {0,0,-25},
        LG_LeftUpLeg = {-10,0,0}, LG_RightUpLeg = {-10,0,0},
        LG_LeftLeg = {20,0,0}, LG_RightLeg = {20,0,0},
        LG_LeftFoot = {-10,0,0}, LG_RightFoot = {-10,0,0},
    },
}
