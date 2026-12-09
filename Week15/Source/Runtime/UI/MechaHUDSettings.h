#pragma once
#include "Core/Misc/Paths.h"
#include <algorithm>
#include <cmath>
#include <fstream>

// Presentation only. Reloaded when a mecha begins play; never changes combat tuning.
struct FMechaHUDSettings
{
    float HitDuration=.12f,StrongHitDuration=.12f,KillDuration=.25f,BlockedDuration=.12f;
    float HitSize=10,StrongHitSize=15,KillSize=17,MarkerGap=8,MarkerWidth=2;
    float RingEmphasisDuration=.10f,MergeInterval=.06f,HitSoundInterval=.08f,KillSoundInterval=.15f;
    float ReticleRadius=90,ReticleOpacity=.32f,ReticleWidth=1.2f,HitVolume=.3f,KillVolume=.3f;
    void Load()
    {
        std::ifstream File(FPaths::ProjectContentDir()/"UI/MechaHUD.json");
        const auto J=nlohmann::json::parse(File,nullptr,false);
        if(!J.is_object())return;
        auto Read=[&](const char* Key,float& Value,float Min,float Max)
        {
            if(J.contains(Key)&&J[Key].is_number())
            {
                const float V=J[Key].get<float>();
                if(std::isfinite(V))Value=std::clamp(V,Min,Max);
            }
        };
        Read("HitDuration",HitDuration,.01f,2);Read("StrongHitDuration",StrongHitDuration,.01f,2);
        Read("KillDuration",KillDuration,.01f,2);Read("BlockedDuration",BlockedDuration,.01f,2);
        Read("HitSize",HitSize,2,40);Read("StrongHitSize",StrongHitSize,2,40);Read("KillSize",KillSize,2,40);
        Read("MarkerGap",MarkerGap,4,24);Read("MarkerWidth",MarkerWidth,1,6);
        Read("RingEmphasisDuration",RingEmphasisDuration,.01f,1);Read("MergeInterval",MergeInterval,.01f,1);
        Read("HitSoundInterval",HitSoundInterval,.01f,1);Read("KillSoundInterval",KillSoundInterval,.01f,1);
        Read("ReticleRadius",ReticleRadius,40,150);Read("ReticleOpacity",ReticleOpacity,.05f,1);
        Read("ReticleWidth",ReticleWidth,.5f,4);Read("HitVolume",HitVolume,0,1);Read("KillVolume",KillVolume,0,1);
    }
};
