#pragma once
#include "Components/AudioComponent.h"
#include "GameFramework/Actor.h"
#include <array>
#include <algorithm>
#include <cmath>

struct FMechaBoostAudioState
{
    int Mode=0, ActiveLoops=0, ActiveOneShots=0, QuickStarts=0, AssaultStarts=0;
    bool Ready=false;
    float MaxLoopGain=0, AssaultRamp=0;
};

// One set of voices per machine, driven by the VFX state after movement/animation.
class FMechaBoostAudio
{
public:
    explicit FMechaBoostAudio(AActor& InOwner) : Owner(InOwner)
    {
        const char* Loops[]={"MoveJet","JetLayer","RiseJet","RiseLayer","AssaultWind"};
        State.Ready=true;
        for(int I=0;I<5;++I)
        {
            Loop[I].Audio=Create(std::format("AC6BoostAudio{}",Loops[I]),Loops[I],true,
                I==0?"Audio/MechaThruster.wav":"");
            State.Ready=State.Ready&&Loop[I].Audio&&Loop[I].Audio->GetSound();
        }
        // Six voices preserve the tail when consecutive QB variations overlap.
        for(int I=0;I<6;++I)
        {
            Quick[I]=Create(std::format("AC6QuickAudio{}",I),std::format("Quick{}",I%3),false);
            State.Ready=State.Ready&&Quick[I]&&Quick[I]->GetSound();
        }
        AssaultStart=Create("AC6AssaultStartAudio","AssaultStart",false);
        State.Ready=State.Ready&&AssaultStart&&AssaultStart->GetSound();
        KRS_LOG(Info,"[MechaBoostAudio] ready={} energy loops=5 quick voices=6",State.Ready);
    }

    ~FMechaBoostAudio() { Stop(); }

    void Stop()
    {
        for(auto& L:Loop) { if(L.Audio)L.Audio->Stop(); L.Gain=0; }
        for(auto* Q:Quick)if(Q)Q->Stop();
        if(AssaultStart)AssaultStart->Stop();
        AssaultGain=0;
        State.Mode=State.ActiveLoops=State.ActiveOneShots=0;
        State.MaxLoopGain=State.AssaultRamp=0;
    }

    void Update(float DT,int Mode,bool QuickEntry,bool AssaultEntry,float AssaultRamp,bool Allowed)
    {
        if(!State.Ready||!Allowed) { Stop();return; }
        State.Mode=Mode;State.AssaultRamp=Mode==3?AssaultRamp:0;
        if(QuickEntry)
        {
            auto* Q=Quick[NextQuick];NextQuick=(NextQuick+1)%int(Quick.size());
            Q->SetVolumeMultiplier(.55f);Q->Play();++State.QuickStarts;
        }
        if(AssaultEntry)
        {
            AssaultGain=.45f;AssaultStart->SetVolumeMultiplier(AssaultGain);
            AssaultStart->Play();++State.AssaultStarts;
        }
        if(Mode!=3&&AssaultGain>0)
        {
            const float ReleaseTime = Mode == 0 ? 0.34f : 0.12f;
            AssaultGain=std::max(0.f,AssaultGain-DT*(.45f/ReleaseTime));
            AssaultStart->SetVolumeMultiplier(AssaultGain);
            if(AssaultGain<=0)AssaultStart->Stop();
        }

        std::array<float,5> Target{};
        if(Mode==1) { Target[0]=.25f; }
        else if(Mode==4) { Target[2]=.27f;Target[3]=.15f; }
        else if(Mode==3)
        {
            // Uses the exact same launch ramp as the visible jet shells.
            const float Ramp=.45f+.55f*AssaultRamp;
            Target[1]=.16f*Ramp;Target[3]=.22f*Ramp;Target[4]=.12f*Ramp;
        }
        State.ActiveLoops=0;State.MaxLoopGain=0;
        for(int I=0;I<5;++I)
        {
            auto& L=Loop[I];const float T=Target[I];
            if (T == 0.0f && Mode == 0)
            {
                L.Gain *= std::exp(-9.0f * DT);
                if (L.Gain < 0.003f) L.Gain = 0.0f;
            }
            else
            {
                const float Step=DT*(T>L.Gain?4.f:3.f);
                L.Gain+=std::clamp(T-L.Gain,-Step,Step);
            }
            L.Audio->SetVolumeMultiplier(L.Gain);
            if(L.Gain>0)
            {
                if(!L.Audio->IsPlaying())L.Audio->Play();
                if(L.Audio->IsPlaying())
                {
                    ++State.ActiveLoops;State.MaxLoopGain=std::max(State.MaxLoopGain,L.Gain);
                }
            }
            else L.Audio->Stop();
        }
        // QB returns to idle without cutting the one-shot's natural tail.
        State.ActiveOneShots=AssaultStart->IsPlaying()?1:0;
        for(auto* Q:Quick)if(Q->IsPlaying())++State.ActiveOneShots;
    }

    const FMechaBoostAudioState& GetState() const { return State; }

private:
    struct FLoop { UAudioComponent* Audio=nullptr;float Gain=0; };
    AActor& Owner;
    std::array<FLoop,5> Loop;
    std::array<UAudioComponent*,6> Quick{};
    UAudioComponent* AssaultStart=nullptr;
    FMechaBoostAudioState State;
    int NextQuick=0;
    float AssaultGain=0;

    UAudioComponent* Create(const FString& Name,const FString& Asset,bool Looping,const FString& OverridePath={})
    {
        auto* C=Cast<UAudioComponent>(Owner.FindComponentByName(FName(Name)));
        if(!C)C=Cast<UAudioComponent>(Owner.AddComponent(UAudioComponent::StaticClass(),FName(Name)));
        if(!C)return nullptr;
        C->Stop();
        // AddComponent registers immediately in a live world; configure while unregistered.
        C->UnregisterComponent();C->SetAutoActivate(false);
        C->SetupAttachment(Owner.GetRootComponent());
        C->SoundPath=OverridePath.empty()?std::format("Audio/AC6Boost/{}.wav",Asset):OverridePath;
        C->bLooping=Looping;C->VolumeMultiplier=0;C->PitchMultiplier=1;
        // World units are metres here; retain the source's stereo field.
        C->bAllowSpatialization=false;
        C->RegisterComponent();C->SetComponentTickEnabled(false);
        return C;
    }
};
