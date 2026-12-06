-- 점령 보상: 점령이 끝나면 하늘에서 메카(AMechaCharacter)가 떨어지고, 플레이어가 다가가 E로 탄다.
-- 점령 지점 액터(Main_CapturePoint)에 DropZoneCapturePoint.lua와 함께 ScriptComponent로 붙인다.
--
--   1. CONFIG.trigger 게임 값이 1이 되면 CONFIG.delay초 뒤 착지 지점(이 액터 아래 바닥)에 경고 고리를 띄운다
--   2. 메카를 CONFIG.height m 위에 만들고 CONFIG.fallTime초 동안 내리꽂는다
--   3. 착지: 화면 흔들림·충격파 + 메카 ASC에 Event.Mecha.Landed (MechaGAS.lua의 MechaLanding: 주변 적에게 피해·경직)
--   4. 플레이어가 CONFIG.boardRadius 안에 오면 MechaBoardPrompt = 1 (PlayerHUD: "[E] BOARD MECHA"). E를 누르면
--      컨트롤러가 메카를 조종하고(PossessPawn) 보병 플레이어 액터는 없앤다. 그 뒤로는 메카가 플레이어다 (보스방까지)
-- 테스트: PIE 중 콘솔 `SetGameValue DropZoneCaptured 1`

local EnemyCore = require("Enemy/EnemyCore")

local CONFIG = {
    trigger = "DropZoneCaptured",
    mechaClass = "AMechaCharacter",
    mechaName = "PlayerMecha",
    delay = 2.0,                -- 점령 완료 뒤 떨어지기 시작할 때까지
    warnTime = 1.2,             -- 경고 고리만 보이는 시간 (그 뒤 낙하)
    height = 70.0,              -- 낙하 시작 높이 (m)
    fallTime = 1.6,             -- 낙하 시간 (가속하며 내리꽂힌다)
    landOffset = FVector(0, 0, 0), -- 이 액터 기준 착지 지점
    impactRadius = 9.0,         -- 착지 충격파 반경
    impactDamage = 60,          -- 착지 충격파 raw 피해 (× 메카 AttackPower)
    impactShake = 0.9,
    landingPoseTime = 0.9,      -- 착지 자세(무릎 굽힘) 시간
    landingPoseScale = 2.2,     -- 굽힘 배율 (평소 착지 1)
    impactParticles = { "Particles/BoostShockwave.particle", "Particles/EnemyRobotExplosion.particle" },
    boardRadius = 5.0,          -- 이 거리(수평) 안에서 E로 탄다
    boardKey = "E",
    ringColor = { 0.3, 0.85, 1.0, 0.9 },
}

local phase = "wait"            -- wait → warn → fall → ready → boarded
local timer = 0.0
local mecha
local landing                   -- 착지했을 때 메카 위치 (캡슐 가운데)
local top

local function SetValue(name, value)
    pcall(function() SetGameValue(name, value) end)
end

local function Horizontal(v) return FVector(v.x, v.y, 0.0) end

local function HalfHeight()
    local ok, value = pcall(function() return mecha:GetCapsuleHalfHeight() end)
    return ok and value or 2.0
end

local function FacePlayer(location)
    local player = GetPlayerPawn()
    if not player or not player:IsValid() then return FRotator() end
    local d = Horizontal(player.Location - location)
    if d:Length() < 0.01 then return FRotator() end
    return FRotator(0.0, math.deg(math.atan(d.y, d.x)), 0.0)
end

local function StartWarning()
    phase, timer = "warn", 0.0
    local ground = EnemyCore.GroundAt(obj.Location + CONFIG.landOffset)
    EnemyCore.ShowTelegraph(ground, CONFIG.impactRadius, CONFIG.warnTime + CONFIG.fallTime, CONFIG.ringColor)
    landing = ground
    print("[MechaDrop] incoming at " .. tostring(ground))
end

local function StartFall()
    phase, timer = "fall", 0.0
    top = landing + FVector(0, 0, CONFIG.height)
    mecha = SpawnActor(CONFIG.mechaClass, top, FacePlayer(landing), { name = CONFIG.mechaName })
    if not mecha then
        print("[MechaDrop] failed to spawn " .. CONFIG.mechaClass)
        phase = "boarded"
        return
    end
    landing = landing + FVector(0, 0, HalfHeight() + 0.05)
    top = landing + FVector(0, 0, CONFIG.height)
end

local function Land()
    phase = "ready"
    mecha.Location = landing
    pcall(function() mecha:StopMovement() end)
    -- 70m에서 떨어진 무게: 무릎을 깊게 꺾었다가 천천히 일어선다
    pcall(function() mecha:PlayMechaLanding(CONFIG.landingPoseTime, CONFIG.landingPoseScale) end)
    pcall(function() StartCameraShake(CONFIG.impactShake) end)
    local ground = landing - FVector(0, 0, HalfHeight())
    for _, path in ipairs(CONFIG.impactParticles) do EnemyCore.SpawnFx(path, ground, nil, 3.0) end
    -- 착지 충격파는 메카 ASC의 어빌리티(MechaLanding)가 준다
    if mecha:SendMessage("MechaLanded", CONFIG.impactRadius, CONFIG.impactDamage) == nil then
        print("[MechaDrop] mecha has no MechaGAS script (landing impact skipped)")
    end
    print("[MechaDrop] landed")
end

local function Board(player)
    if not PossessPawn(mecha) then
        print("[MechaDrop] PossessPawn failed")
        return
    end
    phase = "boarded"
    SetValue("MechaBoardPrompt", 0)
    SetValue("MechaBoarded", 1)
    SetValue("PlayerCanInteract", 0)
    print("[MechaDrop] boarded " .. mecha.Name)
    -- 조종사는 메카 안으로 들어간다: 보병 플레이어(무기·HUD·체력 스크립트 포함)를 없앤다
    if player and player:IsValid() and player.UUID ~= mecha.UUID then player:Destroy() end
end

function BeginPlay()
    phase, timer = "wait", 0.0
    mecha, landing, top = nil, nil, nil
    SetValue("MechaBoardPrompt", 0)
    SetValue("MechaBoarded", 0)
end

function Tick(dt)
    if phase == "wait" then
        if GetGameValue(CONFIG.trigger, 0) >= 1 then
            timer = timer + dt
            if timer >= CONFIG.delay then StartWarning() end
        end
    elseif phase == "warn" then
        timer = timer + dt
        if timer >= CONFIG.warnTime then StartFall() end
    elseif phase == "fall" then
        if not mecha or not mecha:IsValid() then phase = "boarded" return end
        timer = timer + dt
        local t = math.min(1.0, timer / CONFIG.fallTime)
        mecha.Location = top + (landing - top) * (t * t)
        if t >= 1.0 then Land() end
    elseif phase == "ready" then
        if not mecha or not mecha:IsValid() then
            phase = "boarded"
            SetValue("MechaBoardPrompt", 0)
            return
        end
        local player = GetPlayerPawn()
        local near = player and player:IsValid() and player.UUID ~= mecha.UUID
            and GetGameValue("PlayerDead", 0) < 1
            and Horizontal(player.Location - mecha.Location):Length() <= CONFIG.boardRadius
            and math.abs(player.Location.z - mecha.Location.z) <= 4.0
        SetValue("MechaBoardPrompt", near and 1 or 0)
        if near and IsKeyPressed(CONFIG.boardKey) then Board(player) end
    end
end

function EndPlay()
    SetValue("MechaBoardPrompt", 0)
end
