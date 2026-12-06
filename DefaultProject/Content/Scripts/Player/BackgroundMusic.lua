-- 플레이어와 수명이 분리된 2D 배경음악. 메카 탑승으로 보병이 삭제되어도 계속 재생한다.
local hacking, skynet
local current

local function stopMusic()
    if hacking and hacking:IsValid() then hacking:Deactivate() end
    if skynet and skynet:IsValid() then skynet:Deactivate() end
    current = nil
end

function BeginPlay()
    hacking = GetComponentByName("HackingMusic")
    skynet = GetComponentByName("SkynetMusic")
    stopMusic()
    SetGameValue("MechaDropMusicReady", 0)
end

function Tick(dt)
    local nextMusic
    if GetGameValue("MechaDropMusicReady", 0) >= 1 then
        nextMusic = skynet
    else
        local player = GetPlayerPawn()
        if player and player:IsValid() and player:SendMessage("IsFPSPlayer") then
            nextMusic = hacking
        end
    end
    if nextMusic == current then return end
    stopMusic()
    if nextMusic and nextMusic:IsValid() then
        nextMusic:Activate(true)
        current = nextMusic
    end
end

function EndPlay()
    stopMusic()
end
