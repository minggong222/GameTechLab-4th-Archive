-- 보스 포털 트리거. 포털 막 앞에 놓은 액터(보이지 않는 큐브 등)에 ScriptComponent로 붙인다.
-- 점령(DropZoneCapturePoint.lua)이 끝나 CONFIG.unlockValue가 1이 되기 전에는 닫혀 있다:
--   - 포털 막(CONFIG.membraneName 액터)을 숨겨 두고, 열리는 순간 보이게 한다
--   - 닫혀 있을 때 들어오면 HUD에 안내를 띄운다 (게임 값 PortalLocked = 1, PlayerHUD.lua가 읽는다)
-- 열린 뒤 들어오면 점령 HUD 값을 지우고 CONFIG.level을 연다.
-- 테스트: PIE 중 콘솔 `SetGameValue DropZoneCaptured 1`

local Cinematic = require("Cinematic/CinematicPlayer")

local CONFIG = {
    level = "DropZoneBoss",
    unlockValue = "DropZoneCaptured",
    membraneName = "Main_TransferGate_Membrane",
    halfWidth = 2.8,
    halfDepth = 1.25,
    halfHeight = 3.3,
    openShake = 0.3,
}

local playerWasInside = false
local unlocked = false
local membrane
local departure
local traveling

local function SetMembraneVisible(visible)
    if membrane and membrane:IsValid() then
        pcall(function() membrane:SetVisible(visible) end)
    end
end

local function IsInside(player)
    local offset = player.Location - obj.Location
    local yaw = math.rad(obj.Rotation.yaw)
    local cosine = math.cos(yaw)
    local sine = math.sin(yaw)
    local across = offset.x * cosine + offset.y * sine
    local depth = -offset.x * sine + offset.y * cosine
    return math.abs(across) <= CONFIG.halfWidth
        and math.abs(depth) <= CONFIG.halfDepth
        and math.abs(offset.z) <= CONFIG.halfHeight
end

local function Unlock()
    unlocked = true
    SetMembraneVisible(true)
    SetGameValue("PortalLocked", 0)
    print("[Portal] unlocked")
end

local function Travel()
    -- 게임 값은 레벨을 넘어가도 남는다: 보스 맵 HUD에 점령 문구가 다시 뜨지 않게 지운다
    SetGameValue("CaptureState", 0)
    SetGameValue("CaptureProgress", 0)
    SetGameValue("CaptureEnemies", 0)
    SetGameValue("PortalLocked", 0)
    departure = Cinematic.new({
        sequence = "Sequences/DropZoneBossDepart.sequence",
        duration = 7.5,   -- 무전 대사에 맞췄다 (retime_sequence.py "0:0,2.2:4.9,2.9:5.8,3.9:6.9,4.6:7.5")
        restore = false,
        cues = {
            { radio = "cine_depart_1", from = 0.3 },   -- 다가간다  0.3 ~ 5.0
            { radio = "cine_depart_2", from = 5.0 },   -- 뛰어든다  5.0 ~ 6.8 (5.8부터 암전)
        },
        onFinish = function()
            traveling = true
            OpenLevel(CONFIG.level)
            return "travel"
        end,
    })
    departure:Prepare()
end

function BeginPlay()
    departure, traveling = nil, false
    playerWasInside = false
    unlocked = false
    membrane = GetActorByName(CONFIG.membraneName)
    SetMembraneVisible(false)
    SetGameValue("PortalLocked", 0)
end

function Tick(dt)
    if departure then
        departure:Tick(dt)
        return
    end

    local unlockValue = GetGameValue("DropZoneHUDActive", 0) >= 1
        and "DropZoneBossApproachOpen" or CONFIG.unlockValue
    if not unlocked and GetGameValue(unlockValue, 0) >= 1 then
        Unlock()
        if CONFIG.openShake > 0.0 then pcall(function() StartCameraShake(CONFIG.openShake) end) end
    end

    local player = GetPlayerPawn()
    if not player then
        playerWasInside = false
        return
    end

    local inside = IsInside(player)
    if not unlocked then
        SetGameValue("PortalLocked", inside and 1 or 0)
    elseif inside and not playerWasInside then
        Travel()
    end
    playerWasInside = inside
end

function EndPlay()
    if departure and not traveling then departure:Shutdown(true) end
    departure = nil
end
