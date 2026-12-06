-- 점령 보상: 점령이 끝나면 하늘에서 메카(AMechaCharacter)가 떨어지고, 플레이어가 다가가 E로 탄다.
-- 점령 지점 액터(Main_CapturePoint)에 DropZoneCapturePoint.lua와 함께 ScriptComponent로 붙인다.
--
--   1. CONFIG.trigger 게임 값이 1이 되면 CONFIG.delay초 뒤 컷씬(CONFIG.cutsceneWidget, 지금은 임시 이미지)을 CONFIG.cutsceneTime초 보여 준다
--      (Space로 건너뛴다). 컷씬 동안 보병 플레이어는 무적(GE_MechaDropCutsceneInvulnerable → State.Invulnerable). 진짜 컷씬이 생기면 StartCutscene/EndCutscene만 바꾸면 된다
--   2. 착지 지점(이 액터 아래 바닥)에 경고 고리를 띄우고 시네마틱 카메라로 바꾼다 (StartCinematic: 강하·착지·적이 날아가는
--      장면까지 보여 주고 플레이어 시점으로 돌아온다. HUD는 CinematicActive 동안 내려간다)
--   3. 메카를 착지 지점 위 비스듬히 먼 하늘(CONFIG.height, CONFIG.approach)에 만들고 CONFIG.fallTime초 동안 가속하며 사선으로
--      내리꽂는다. 몸을 돌리며 떨어지고 연기 꼬리를 남긴다. 낙하 자세(두 팔 V자·한 무릎 들기, SetMechaDropPose)는 C++ MechaAnimInstance가 그린다
--   4. 착지: 오른발을 넓게 내딛고 왼무릎을 꿇은 채 왼주먹으로 땅을 짚는 자세(칼은 옆에 세운다) → CONFIG.heroHold초 뒤 일어선다. 충격파 파티클·바깥으로 퍼지는 먼지 고리·화면 흔들림
--      + 메카 ASC에 Event.Mecha.Landed (MechaGAS.lua의 MechaLanding: 반경 안 적을 사방으로 날려 보내고 피해·경직)
--   4. 플레이어가 CONFIG.boardRadius 안에 오면 MechaBoardPrompt = 1 (PlayerHUD: "[E] BOARD MECHA"). E를 누르면
--      컨트롤러가 메카를 조종하고(PossessPawn) 보병 플레이어 액터는 없앤다. 그 뒤로는 메카가 플레이어다 (보스방까지)
-- 테스트: PIE 중 콘솔 `SetGameValue DropZoneCaptured 1`

local EnemyCore = require("Enemy/EnemyCore")
local AbilitySystem = require("GAS/AbilitySystem")
local Effect = require("GAS/Effect")

-- 컷씬 동안 보병 플레이어는 무적 (화면이 가려져 있는 동안 맞지 않게). 컷씬이 끝나면 뗀다
local CutsceneInvulnerable = Effect.Infinite({
    name = "GE_MechaDropCutsceneInvulnerable",
    grantedTags = { "State.Invulnerable" },
})

local CONFIG = {
    trigger = "DropZoneCaptured",
    mechaClass = "AMechaCharacter",
    mechaName = "PlayerMecha",
    delay = 2.0,                -- 점령 완료 뒤 컷씬까지
    cutsceneWidget = "Content/UI/MechaDropCutscene.widget", -- 임시 컷씬 (이미지 한 장)
    cutsceneTime = 3.5,
    cutsceneSkipKey = "space",
    -- 시네마틱: 컷씬이 끝나면 카메라가 플레이어 쪽 대각선에서 하늘 → 떨어지는 메카 → 착지·적이 날아가는 장면을 보여 주고
    -- 착지 뒤 cinematicHold초가 지나면 플레이어 시점으로 돌아온다 (Space로 건너뛴다). 그동안 HUD는 내리고(CinematicActive)
    -- 플레이어는 무적, 돌아온 뒤에도 invulnerableGrace초 더 무적
    letterboxWidget = "Content/UI/MechaDropLetterbox.widget",
    cinematicDistance = 10.0,   -- 착지 지점에서 카메라까지 수평 거리 (플레이어 쪽)
    cinematicSide = 4.5,        -- 옆으로 비킨 거리
    cinematicHeight = 2.2,      -- 착지 지점 바닥 위 카메라 높이
    cinematicLookRate = 7.0,    -- 카메라가 목표를 따라가는 빠르기
    cinematicHold = 3.2,        -- 착지 뒤 시네마틱을 더 보여 주는 시간
    cinematicBlendBack = 0.8,   -- 플레이어 시점으로 돌아가는 블렌드 시간
    invulnerableGrace = 1.5,
    warnTime = 1.0,             -- 경고 고리만 보이는 시간 (그 뒤 낙하)
    height = 95.0,              -- 낙하 시작 높이 (m)
    approach = 30.0,            -- 낙하 시작 지점의 수평 거리 (플레이어 반대편에서 비스듬히 날아든다)
    fallTime = 2.1,             -- 낙하 시간 (가속하며 내리꽂힌다)
    spinDegrees = 150.0,        -- 낙하하며 도는 각도 (착지할 때 플레이어를 본다)
    trailInterval = 0.06,       -- 연기 꼬리 간격 (초)
    trailParticles = { "Particles/EnemyMechImpact.particle", "Particles/FootThruster.particle" },
    landOffset = FVector(0, 0, 0), -- 이 액터 기준 착지 지점
    impactRadius = 14.0,        -- 착지 충격파 반경 (적이 날아가는 범위)
    impactDamage = 60,          -- 착지 충격파 raw 피해 (× 메카 AttackPower)
    impactShake = 1.4,
    heroHold = 2.5,             -- 착지 자세(주먹으로 땅 짚기)로 버티는 시간
    impactParticles = { "Particles/MechaDropShockwave.particle", "Particles/BoostShockwave.particle",
                        "Particles/EnemyRobotExplosion.particle" },
    -- 바깥으로 퍼지는 먼지 고리: 반경 r에 n개, delay초 뒤
    dustRings = { { r = 2.5, n = 6, delay = 0.0 }, { r = 5.5, n = 9, delay = 0.08 }, { r = 9.0, n = 12, delay = 0.17 },
                  { r = 12.5, n = 14, delay = 0.27 }, { r = 15.5, n = 16, delay = 0.38 } },
    dustParticles = { "Particles/EnemyToiletMechSmash.particle", "Particles/EnemySpiderSlam.particle" },
    boardRadius = 5.0,          -- 이 거리(수평) 안에서 E로 탄다
    boardKey = "E",
    ringColor = { 0.3, 0.85, 1.0, 0.9 },
}

local phase = "wait"            -- wait → cutscene → warn → fall → ready → boarded
local timer = 0.0
local mecha
local landing                   -- 착지했을 때 메카 위치 (캡슐 가운데)
local top
local cutscene                  -- 임시 컷씬 위젯
local invulnerable              -- { asc, handle } 컷씬·시네마틱 무적
local cinematic                 -- { camera, letterbox, look, timer } 강하 시네마틱
local startYaw, endYaw = 0.0, 0.0
local trailTimer = 0.0
local heroTimer = -1.0
local pending = {}              -- { at = 남은 시간, fn = 함수 } 착지 연출 예약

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

local function After(delay, fn) pending[#pending + 1] = { at = delay, fn = fn } end

local function StartCutscene()
    phase, timer = "cutscene", 0.0
    local player = GetPlayerPawn()
    local asc = player and player:IsValid() and AbilitySystem.Find(player)
    if asc then invulnerable = { asc = asc, handle = asc:ApplyEffectToSelf(CutsceneInvulnerable) } end
    local ok, widget = pcall(function() return CreateWidget(CONFIG.cutsceneWidget) end)
    if ok and widget then
        cutscene = widget
        pcall(function() cutscene:AddToViewport(100) end)
    else
        print("[MechaDrop] cutscene widget failed: " .. tostring(widget))
    end
end

local function EndInvulnerable()
    if invulnerable then pcall(function() invulnerable.asc:RemoveEffect(invulnerable.handle) end) end
    invulnerable = nil
end

local function EndCutscene()
    if cutscene then pcall(function() cutscene:RemoveFromViewport() end) end
    cutscene = nil

end

local function LookRotation(from, to)
    local look = to - from
    local horizontal = math.sqrt(look.x * look.x + look.y * look.y)
    -- 이 엔진의 FRotator 피치는 + 가 아래를 본다
    return FRotator(math.deg(math.atan(-look.z, horizontal)), math.deg(math.atan(look.y, look.x)), 0.0)
end

-- 착지 지점(ground)을 플레이어 쪽 대각선에서 보는 카메라를 세운다. 벽에 막히면 당겨 온다
local function StartCinematic(ground)
    local player = GetPlayerPawn()
    local toPlayer = player and player:IsValid() and Horizontal(player.Location - ground) or FVector(1, 0, 0)
    toPlayer = toPlayer:Length() > 0.1 and toPlayer:Normalize() or FVector(1, 0, 0)
    local side = FVector(-toPlayer.y, toPlayer.x, 0.0)
    local eye = ground + FVector(0, 0, CONFIG.cinematicHeight)
    local offset = toPlayer * CONFIG.cinematicDistance + side * CONFIG.cinematicSide
    local distance = offset:Length()
    local hit = Raycast(eye, offset:Normalize())
    if hit then distance = math.max(4.0, math.min(distance, (hit - eye):Length() - 1.0)) end
    local position = eye + offset:Normalize() * distance
    local look = ground + FVector(0, 0, 10.0)
    local camera = SpawnActor("ACameraActor", position, LookRotation(position, look), {})
    if not camera then print("[MechaDrop] cinematic camera failed") return end
    cinematic = { camera = camera, look = look, timer = -1.0 }
    pcall(function() SetViewTargetWithBlend(camera, 0.0) end)
    local ok, widget = pcall(function() return CreateWidget(CONFIG.letterboxWidget) end)
    if ok and widget then
        cinematic.letterbox = widget
        pcall(function() widget:AddToViewport(100) end)
    end
    SetValue("CinematicActive", 1)
end

local function EndCinematic()
    if not cinematic then return end
    local camera, letterbox = cinematic.camera, cinematic.letterbox
    cinematic = nil
    if letterbox then pcall(function() letterbox:RemoveFromViewport() end) end
    SetValue("CinematicActive", 0)
    local player = GetPlayerPawn()
    if player and player:IsValid() then pcall(function() SetViewTargetWithBlend(player, CONFIG.cinematicBlendBack) end) end
    After(CONFIG.cinematicBlendBack + 0.2, function() if camera:IsValid() then camera:Destroy() end end)
    After(CONFIG.invulnerableGrace, EndInvulnerable)
end

-- 카메라가 지금 볼 곳: 경고 중엔 하늘, 낙하 중엔 메카, 착지 뒤엔 메카 몸통
local function UpdateCinematic(dt)
    if not cinematic then return end
    if not cinematic.camera:IsValid() then EndCinematic() return end
    local target = cinematic.look
    if phase == "fall" and mecha and mecha:IsValid() then
        target = mecha.Location
    elseif phase == "ready" and landing then
        target = landing - FVector(0, 0, 0.6)
        cinematic.timer = cinematic.timer < 0.0 and 0.0 or cinematic.timer + dt
        if cinematic.timer >= CONFIG.cinematicHold then EndCinematic() return end
    end
    local alpha = 1.0 - math.exp(-CONFIG.cinematicLookRate * dt)
    cinematic.look = cinematic.look + (target - cinematic.look) * alpha
    local camera = cinematic.camera
    camera.Rotation = LookRotation(camera.Location, cinematic.look)
    if IsKeyPressed(CONFIG.cutsceneSkipKey) then EndCinematic() end
end

local function StartWarning()
    phase, timer = "warn", 0.0
    local ground = EnemyCore.GroundAt(obj.Location + CONFIG.landOffset)
    EnemyCore.ShowTelegraph(ground, CONFIG.impactRadius, CONFIG.warnTime + CONFIG.fallTime, CONFIG.ringColor, true) -- 착지 지점 표시 (공격 예고 아님)
    landing = ground
    StartCinematic(ground)
    print("[MechaDrop] incoming at " .. tostring(ground))
end

local function StartFall()
    phase, timer, trailTimer = "fall", 0.0, 0.0
    -- 플레이어 반대편 하늘에서 비스듬히 날아든다 (플레이어 쪽으로 내리꽂혀 잘 보인다)
    local face = FacePlayer(landing)
    endYaw = face.yaw
    local away = FVector(-math.cos(math.rad(endYaw)), -math.sin(math.rad(endYaw)), 0.0)
    startYaw = endYaw - CONFIG.spinDegrees
    top = landing + away * CONFIG.approach + FVector(0, 0, CONFIG.height)
    mecha = SpawnActor(CONFIG.mechaClass, top, FRotator(0.0, startYaw, 0.0), { name = CONFIG.mechaName })
    if not mecha then
        print("[MechaDrop] failed to spawn " .. CONFIG.mechaClass)
        phase = "boarded"
        return
    end
    landing = landing + FVector(0, 0, HalfHeight() + 0.05)
    top = landing + away * CONFIG.approach + FVector(0, 0, CONFIG.height)
    pcall(function() mecha:SetMechaDropPose(1.0, 0.0) end)
end

local function Fall(dt)
    timer = timer + dt
    local t = math.min(1.0, timer / CONFIG.fallTime)
    -- 높이는 가속(t²), 수평은 조금 먼저 붙는다(사선이 끝에서 살짝 서며 꽂힌다)
    local h = 1.0 - (1.0 - t) ^ 1.6
    local horizontal = Horizontal(top - landing) * (1.0 - h)
    mecha.Location = FVector(landing.x, landing.y, top.z + (landing.z - top.z) * t * t) + horizontal
    local spin = 1.0 - (1.0 - t) ^ 2
    mecha.Rotation = FRotator(0.0, startYaw + (endYaw - startYaw) * spin, 0.0)
    trailTimer = trailTimer - dt
    if trailTimer <= 0.0 and t < 0.85 then -- 땅 가까이선 끊는다 (착지 자세가 연기에 가리지 않게)
        trailTimer = CONFIG.trailInterval
        for _, path in ipairs(CONFIG.trailParticles) do EnemyCore.SpawnFx(path, mecha.Location, nil, 1.5) end
    end
    return t >= 1.0
end

local function DustRing(ground, ring)
    for i = 1, ring.n do
        local a = (i + ring.r * 0.37) * (2.0 * math.pi / ring.n)
        local path = CONFIG.dustParticles[(i % #CONFIG.dustParticles) + 1]
        EnemyCore.SpawnFx(path, ground + FVector(math.cos(a) * ring.r, math.sin(a) * ring.r, 0.3), nil, 2.5)
    end
    EnemyCore.SpawnGroundDecal(ground, ring.r, 0.9, { 1.0, 0.85, 0.6, 0.8 }, EnemyCore.RING_TEXTURE, { 0.0, 0.03, 0.15, 0.7 })
end

local function Land()
    phase = "ready"
    mecha.Location = landing
    mecha.Rotation = FRotator(0.0, endYaw, 0.0)
    pcall(function() mecha:StopMovement() end)
    -- 한쪽 무릎을 꿇고 손을 짚은 채 버텼다가 일어선다
    pcall(function() mecha:SetMechaDropPose(0.0, 1.0) end)
    heroTimer = CONFIG.heroHold
    if CONFIG.impactShake > 0.0 then pcall(function() StartCameraShake(CONFIG.impactShake) end) end
    local ground = landing - FVector(0, 0, HalfHeight())
    for _, path in ipairs(CONFIG.impactParticles) do EnemyCore.SpawnFx(path, ground + FVector(0, 0, 0.2), nil, 4.0) end
    EnemyCore.SpawnGroundDecal(ground, 5.0, 8.0, { 0.05, 0.04, 0.03, 0.85 }, EnemyCore.ORB_TEXTURE, { 0.0, 0.05, 6.0, 1.8 })
    for _, ring in ipairs(CONFIG.dustRings) do After(ring.delay, function() DustRing(ground, ring) end) end
    if CONFIG.impactShake > 0.0 then After(0.3, function() pcall(function() StartCameraShake(CONFIG.impactShake * 0.5) end) end) end
    -- 착지 충격파(적 날려 보내기·피해)는 메카 ASC의 어빌리티(MechaLanding)가 준다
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
    mecha, landing, top, cutscene, heroTimer, pending = nil, nil, nil, nil, -1.0, {}
    cinematic, invulnerable = nil, nil
    SetValue("CinematicActive", 0)
    SetValue("MechaBoardPrompt", 0)
    SetValue("MechaBoarded", 0)
end

local function UpdatePending(dt)
    for i = #pending, 1, -1 do
        local item = pending[i]
        item.at = item.at - dt
        if item.at <= 0.0 then
            table.remove(pending, i)
            local ok, err = pcall(item.fn)
            if not ok then print("[MechaDrop] " .. tostring(err)) end
        end
    end
    if heroTimer >= 0.0 then
        heroTimer = heroTimer - dt
        if heroTimer < 0.0 and mecha and mecha:IsValid() then pcall(function() mecha:SetMechaDropPose(0.0, 0.0) end) end
    end
end

function Tick(dt)
    UpdatePending(dt)
    UpdateCinematic(dt)
    if phase == "wait" then
        if GetGameValue(CONFIG.trigger, 0) >= 1 then
            timer = timer + dt
            if timer >= CONFIG.delay then StartCutscene() end
        end
    elseif phase == "cutscene" then
        timer = timer + dt
        if timer >= CONFIG.cutsceneTime or (timer > 0.3 and IsKeyPressed(CONFIG.cutsceneSkipKey)) then
            EndCutscene()
            StartWarning()
        end
    elseif phase == "warn" then
        timer = timer + dt
        if timer >= CONFIG.warnTime then StartFall() end
    elseif phase == "fall" then
        if not mecha or not mecha:IsValid() then phase = "boarded" return end
        if Fall(dt) then Land() end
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
    EndCutscene()
    if cinematic then EndCinematic() end
    EndInvulnerable()
    SetValue("MechaBoardPrompt", 0)
end
