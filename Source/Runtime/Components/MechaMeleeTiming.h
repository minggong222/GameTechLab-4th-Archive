#pragma once
// Source seconds at 60 Hz. Chain points match the approved Blender B1/B2/B3 montage.
struct FMechaMeleeTiming { float StrikeStart, StrikeEnd, End, Chain; };
inline FMechaMeleeTiming MechaMeleeTiming(int Index)
{
    if (Index == 2) return {16.f/60, 24.f/60, 59.f/60, 24.f/60};
    if (Index == 3) return {18.f/60, 26.f/60, 60.f/60, 60.f/60};
    return {15.f/60, 24.f/60, 59.f/60, 29.f/60};
}
