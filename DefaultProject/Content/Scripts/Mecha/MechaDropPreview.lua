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
local DropDialogue = require("Mecha/MechaDropDialogue")
local dialogue

-- 컷씬 동안 보병 플레이어는 무적 (화면이 가려져 있는 동안 맞지 않게). 컷씬이 끝나면 뗀다
local CutsceneInvulnerable = Effect.Infinite({
    name = "GE_MechaDropCutsceneInvulnerable",
    grantedTags = { "State.Invulnerable" },
})

local CONFIG = {
    trigger = "MechaFallPreviewTrigger",
    mechaClass = "AMechaCharacter",
    mechaName = "PlayerMecha",
    delay = 0.6,                -- 점령 완료 뒤 컷씬까지
    cutsceneWidget = "Content/UI/MechaDropCutscene.widget", -- 임시 컷씬 (이미지 한 장)
    cutsceneTime = 1.8,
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
    invulnerableGrace = 3600.0,
    warnTime = 0.65,             -- 경고 고리만 보이는 시간 (그 뒤 낙하)
    height = 95.0,              -- 낙하 시작 높이 (m)
    approach = 30.0,            -- 낙하 시작 지점의 수평 거리 (플레이어 반대편에서 비스듬히 날아든다)
    fallTime = 2.1,
    shoulderTime = 1.45,             -- 낙하 시간 (가속하며 내리꽂힌다)
    spinDegrees = 18.0,        -- 낙하하며 도는 각도 (착지할 때 플레이어를 본다)
    landOffset = FVector(0, 0, 0), -- 이 액터 기준 착지 지점
    approachSound = "Cinematics/MechaFallV2/MechaDropApproach.wav",
    impactSound = "Cinematics/MechaFallV2/MechaDropImpact.wav",
    impactVolume = 0.8,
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
local heroTimer = -1.0
local pending = {}              -- { at = 남은 시간, fn = 함수 } 착지 연출 예약

local PreparePreview,StartPreviewCamera,FinishPreviewCamera,StartCloudLayer,UpdatePreviewCamera,SkipPreview
local previewImpactCount=0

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
    StartPreviewCamera()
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
local function StartCinematic(ground) StartPreviewCamera() end
local function EndCinematic() FinishPreviewCamera() end
local function UpdateCinematic(dt) UpdatePreviewCamera(dt) end

local function StartWarning()
    phase, timer = "warn", 0.0
    local ground = EnemyCore.GroundAt(obj.Location + CONFIG.landOffset)
    EnemyCore.ShowTelegraph(ground, CONFIG.impactRadius, CONFIG.warnTime + CONFIG.fallTime, CONFIG.ringColor, true) -- 착지 지점 표시 (공격 예고 아님)
    landing = ground
    StartCinematic(ground)
    print("[MechaDrop] incoming at " .. tostring(ground))
end

local function StartFall()
    phase, timer = "fall", 0.0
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
    if dialogue then dialogue:Play("backup") end
    mecha:SetMechaDropBoost(true, (landing - top):Normalize())
    mecha:SetDropPreviewFists(true);
    pcall(function() mecha:SetMechaDropPose(1.0, 0.0) end)
    StartCloudLayer()
    print("[MechaPreview] SHOULDER, actual PlayerMecha, yaw="..endYaw)
end

local function Fall(dt)
    -- Actors spawned during Tick receive BeginPlay on the next world update.
    mecha:SetDropPreviewFists(true)
    mecha:SetMechaDropPose(1.0,0.0)
    timer = timer + dt
    local t = math.min(1.0, timer / CONFIG.fallTime)
    -- 높이는 가속(t²), 수평은 조금 먼저 붙는다(사선이 끝에서 살짝 서며 꽂힌다)
    local h = 1.0 - (1.0 - t) ^ 1.6
    local horizontal = Horizontal(top - landing) * (1.0 - h)
    local previous = mecha.Location
    mecha.Location = FVector(landing.x, landing.y, top.z + (landing.z - top.z) * t * t) + horizontal
    mecha:SetMechaDropBoost(true, (mecha.Location - previous):Normalize())
    local spin = 1.0 - (1.0 - t) ^ 2
    mecha.Rotation = FRotator(0.0, startYaw + (endYaw - startYaw) * spin, 0.0)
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
    previewImpactCount=previewImpactCount+1
    assert(previewImpactCount==1,"duplicate landing")
    print("[MechaPreview] IMPACT at="..GetGameValue("MechaPreviewElapsed",0).." yaw="..endYaw)
    phase = "ready"
    obj:StopAudio()
    PlaySound2D(CONFIG.impactSound, CONFIG.impactVolume, 1.0, true)
    print("[MechaDrop] LANDING_AUDIO once volume=" .. CONFIG.impactVolume)
    if dialogue then dialogue:AfterLanding() end
    mecha:SetMechaDropBoost(false, FVector())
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
        After(.08,function()
            if mecha and mecha:IsValid() then
                assert(mecha:SendMessage("MechaLanded",CONFIG.impactRadius,CONFIG.impactDamage),"landing GAS did not initialize")
                print("[MechaPreview] deferred skip impact delivered once")
            end
        end)
    end
    print("[MechaDrop] landed")
end

local function Board(player)
    if not PossessPawn(mecha) then
        print("[MechaDrop] PossessPawn failed")
        return
    end
    phase = "boarded"
    if dialogue then dialogue:Shutdown() end
    mecha:SetMechaDropBoost(false, FVector())
    EndInvulnerable()
    SetValue("MechaBoardPrompt", 0)
    SetValue("MechaBoarded", 1)
    SetValue("PlayerCanInteract", 0)
    print("[MechaDrop] boarded " .. mecha.Name)
    -- 조종사는 메카 안으로 들어간다: 보병 플레이어(무기·HUD·체력 스크립트 포함)를 없앤다
    if player and player:IsValid() and player.UUID ~= mecha.UUID then player:Destroy() end
end

-- Attached to Main_CapturePoint in the copied scene only.
local previewInitialized=false
local previewClock=0
local previewEye
local previewGround
local previewFog
local previewInputRestored=false
local previewClouds={}
local function Smooth(x) x=math.max(0,math.min(1,x));return x*x*(3-2*x) end
local function Look(from,to)
    local d=to-from
    return FRotator(math.deg(math.atan(-d.z,math.sqrt(d.x*d.x+d.y*d.y))),math.deg(math.atan(d.y,d.x)),0)
end
local function ClearClouds()
    if previewFog and previewFog:IsValid() then previewFog:SetDropPreviewFog(0,0);previewFog:Destroy() end
    previewFog=nil
    for _,a in ipairs(previewClouds) do if a and a:IsValid() then a:Destroy() end end
    previewClouds={}
end
PreparePreview=function(dt)
    previewClock=previewClock+dt
    if previewInitialized then return true end
    local p=GetPlayerPawn()
    if not p or not p:IsValid() or previewClock<0.25 then return false end
    previewGround=EnemyCore.GroundAt(obj.Location)
    p:StopMovement()
    p.Location=previewGround+FVector(-8.0,0,p:GetCapsuleHalfHeight()+0.08)
    p.Rotation=FRotator(0,0,0)
    SetGameValue('DropZoneIntroPlayed',1)
    SetGameValue('DropZoneCaptured',0)
    SetGameValue('MechaPreviewEnemies',1)
    SetGameValue('MechaFallPreviewTrigger',1)
    previewInitialized=true
    print('[MechaPreview] initialized on copied DropZoneMain, ground='..tostring(previewGround))
    return true
end
StartPreviewCamera=function()
    if cinematic then return end
    local p=GetPlayerPawn()
    local eye=p:GetDropPreviewEye()
    previewEye=eye
    local camera=SpawnActor('ACameraActor',eye,Look(eye,previewGround+FVector(0,0,1.2)),{name='MechaPreviewCamera'})
    assert(camera,'Preview camera could not be created')
    camera:SetDropPreviewFOV(76)
    cinematic={camera=camera,look=previewGround+FVector(0,0,1.2),timer=-1}
    SetGameValue('CinematicActive',1)
    SetViewTargetWithBlend(camera,0)
    local w=CreateWidget(CONFIG.letterboxWidget)
    if w then cinematic.letterbox=w;w:AddToViewport(100) end
    obj:PlayAudio(CONFIG.approachSound)
    print('[MechaPreview] CRISIS, player eye='..tostring(eye))
end
FinishPreviewCamera=function()
    if dialogue then dialogue:Shutdown() end
    if mecha and mecha:IsValid() then mecha:SetMechaDropBoost(false, FVector()) end
    if not cinematic then return end
    if previewImpactCount > 0 then SetGameValue("MechaDropMusicReady", 1) end
    local camera,letterbox=cinematic.camera,cinematic.letterbox
    cinematic=nil
    ClearClouds()
    if letterbox then pcall(function()if letterbox:IsValid() then letterbox:RemoveFromViewport() end end) end
    SetGameValue('CinematicActive',0)
    local player=GetPlayerPawn()
    if player and player:IsValid() then SetViewTargetWithBlend(player,CONFIG.cinematicBlendBack) end
    After(CONFIG.cinematicBlendBack+0.1,function()if camera:IsValid() then camera:Destroy() end end)
    After(CONFIG.invulnerableGrace,EndInvulnerable)
    previewInputRestored=true
    print('[MechaPreview] RESTORED impacts='..previewImpactCount..' actualMecha='..tostring(mecha and mecha:IsValid()))
end
StartCloudLayer=function()
    previewFog=SpawnActor('AExponentialHeightFogActor',previewGround+FVector(0,0,65),FRotator(),{name='MechaPreviewCloudFog'})
    if previewFog then previewFog:SetDropPreviewFog(.042,.94) end
    for i=1,8 do
        local a=i*2.39996
        local p=landing+FVector(12+math.cos(a)*7,math.sin(a)*6,62+(i%3)*5)
        local fx=EnemyCore.SpawnFx('Particles/MechaDropPreviewCloud.particle',p,nil,3.0)
        if fx then previewClouds[#previewClouds+1]=fx end
    end
end
UpdatePreviewCamera=function(dt)
    if not cinematic then return end
    local camera=cinematic.camera
    if not camera:IsValid() then FinishPreviewCamera();return end
    local eye=previewEye
    local target=previewGround+FVector(0,0,1.5)
    local roll=0
    if phase=='cutscene' then
        local q=math.min(1,timer/CONFIG.cutsceneTime)
        eye=eye+FVector(0,.025*math.sin(timer*11),.016*math.sin(timer*15))
        target=previewGround+FVector(0,0,1.2)
        roll=-1.5*math.sin(q*2.5)
        camera:SetDropPreviewFOV(76)
    elseif phase=='warn' then
        local q=Smooth(timer/CONFIG.warnTime)
        target=previewGround+FVector(0,0,1.2+(CONFIG.height-1.2)*q)
        camera:SetDropPreviewFOV(76+4*q)
    elseif phase=='fall' and mecha and mecha:IsValid() then
        local u=math.min(1,timer/CONFIG.fallTime)
        if timer<CONFIG.shoulderTime then
            local head,chest=mecha:GetDropPreviewAnchors()
            local yaw=math.rad(mecha.Rotation.yaw)
            local f=FVector(math.cos(yaw),math.sin(yaw),0)
            local right=FVector(-f.y,f.x,0)
            local q=Smooth(timer/CONFIG.shoulderTime)
            local shake=.014+.095*q*q
            eye=head+f*.60-right*.90+FVector(0,0,.90)
            eye=eye+right*(shake*math.sin(timer*67))+f*(shake*.45*math.sin(timer*91))
            target=eye+f*14+FVector(0,0,-60)
            local r=Look(eye,target)
            r=FRotator(r.pitch+(.15+.85*q*q)*math.sin(timer*81),r.yaw+(.05+.30*q*q)*math.sin(timer*73),(.15+.7*q*q)*math.sin(timer*57))
            camera.Location=eye;camera.Rotation=r
            camera:SetDropPreviewFOV(83+8*q)
            if previewFog and previewFog:IsValid() then
                local clear=Smooth((timer-.55)/.83)
                local pulse=.028*math.exp(-((timer-.72)/.16)^2)
                previewFog:SetDropPreviewFog(.042*(1-clear)+pulse,.94-.35*clear)
            end
            SetGameValue('MechaPreviewShot',3)
            return
        else
            if previewFog and previewFog:IsValid() then previewFog:SetDropPreviewFog(0,0) end
            target=mecha.Location+FVector(0,0,.4)
            camera:SetDropPreviewFOV(80)
            if GetGameValue('MechaPreviewShot',0)~=4 then
                print('[MechaPreview] PILOT VIEW remainingFall='..(CONFIG.fallTime-timer))
            end
            SetGameValue('MechaPreviewShot',4)
        end
    elseif phase=='ready' then
        target=previewGround+FVector(0,0,1.8)
        cinematic.timer=cinematic.timer<0 and 0 or cinematic.timer+dt
        camera:SetDropPreviewFOV(76)
        if cinematic.timer>=CONFIG.cinematicHold then FinishPreviewCamera();return end
    end
    camera.Location=eye
    local r=Look(eye,target)
    camera.Rotation=FRotator(r.pitch,r.yaw,roll)
end
SkipPreview=function()
    if phase=='wait' or phase=='boarded' or not cinematic then return end
    if dialogue then dialogue:Shutdown() end
    obj:StopAudio()
    EndCutscene()
    if not landing then landing=previewGround end
    if not mecha or not mecha:IsValid() then StartFall() end
    if mecha and mecha:IsValid() and phase~='ready' then Fall(CONFIG.fallTime+1);Land() end
    After(.08,function()if mecha and mecha:IsValid() then mecha:SetDropPreviewFists(true);mecha:SetMechaDropPose(0,1) end end)
    FinishPreviewCamera()
    print('[MechaPreview] SKIPPED, landing events='..previewImpactCount)
end

function BeginPlay()
    dialogue = DropDialogue.new(obj)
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
    if not PreparePreview(dt) then return end
    SetGameValue("MechaPreviewElapsed",previewClock)
    if IsKeyPressed("space") and cinematic then SkipPreview();return end
    if dialogue then dialogue:Tick(dt) end
    UpdatePending(dt)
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
    UpdateCinematic(dt)
end

function EndPlay()
    if dialogue then dialogue:Shutdown() end
    if mecha and mecha:IsValid() then mecha:SetMechaDropBoost(false, FVector()) end
    EndCutscene()
    if cinematic then EndCinematic() end
    EndInvulnerable()
    SetValue("MechaBoardPrompt", 0)
end

function OnMenuKey(key)
    if key==121 then
        SetGameValue('MechaFallPreviewTrigger',0)
        SetGameValue('MechaPreviewEnemies',0)
        SetGameValue('CinematicActive',0)
        OpenLevel('DropZoneMain_MechaFallPreview')
        return true
    end
    return false
end
