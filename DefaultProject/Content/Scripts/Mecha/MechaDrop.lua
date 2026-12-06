-- DropZoneCaptured → 3.2초 대기 → 1인칭 위기 → 어깨 시점 강하 → 실제 착지 → E 탑승.
-- 시간은 무전 대사(음성) 길이에 맞췄다: cap_done(2줄) → drop_warn → mecha_ai_backup(낙하) → drop_landed
--   → mecha_ai_controls. 착지 뒤 시네마틱은 cinematicHold 이상, 컷신용 무전이 다 끝날 때까지 (최대 cinematicMaxHold).
-- Main_CapturePoint의 기존 MechaDropScript가 사용한다. 점령/웨이브/시작 위치는 변경하지 않는다.
-- Space는 연출을 건너뛰되 실제 로봇과 착지 충격파는 한 번만 실행한다.
-- PIE 콘솔: SetGameValue DropZoneCaptured 1. 정상 게임은 기존 25초 거점 점령으로 발동.

local EnemyCore = require("Enemy/EnemyCore")
local AbilitySystem = require("GAS/AbilitySystem")
local Effect = require("GAS/Effect")
local DropDialogue = require("Mecha/MechaDropDialogue")
local dialogue
local Radio = require("Story/Radio")

-- 컷씬 동안 보병 플레이어는 무적 (화면이 가려져 있는 동안 맞지 않게). 컷씬이 끝나면 뗀다
local CutsceneInvulnerable = Effect.Infinite({
    name = "GE_MechaDropCutsceneInvulnerable",
    grantedTags = { "State.Invulnerable" },
})

local CONFIG = {
    trigger = "DropZoneCaptured",
    mechaClass = "AMechaCharacter",
    mechaName = "PlayerMecha",
    delay = 3.2,                -- 점령 완료 뒤 컷씬까지 (cap_done 첫 줄)
    cutsceneTime = 4.8,         -- 패드를 바라보는 시간 (cap_done 둘째 줄, 데이비드)
    cutsceneSkipKey = "space",
    -- 플레이어는 무적, 돌아온 뒤에도 invulnerableGrace초 더 무적
    letterboxWidget = "Content/UI/MechaDropLetterbox.widget",
    cinematicHold = 6.5,        -- 착지 뒤 시네마틱을 더 보여 주는 최소 시간 (그 뒤 컷신용 무전이 끝나면 돌아간다)
    cinematicMaxHold = 12.0,    -- 무전이 밀려도 이 이상은 붙잡지 않는다
    cinematicPushIn = 0.22,     -- 착지 뒤 카메라가 메카 쪽으로 다가가는 비율
    cinematicBlendBack = 0.8,   -- 플레이어 시점으로 돌아가는 블렌드 시간
    invulnerableGrace = 1.5,
    warnTime = 3.4,             -- 경고 고리만 보이는 시간 (그 뒤 낙하, drop_warn)
    height = 95.0,              -- 낙하 시작 높이 (m)
    approach = 30.0,            -- 낙하 시작 지점의 수평 거리 (플레이어 반대편에서 비스듬히 날아든다)
    fallTime = 2.1,
    shoulderTime = 1.45,        -- 어깨 시점 이후 마지막 낙하는 파일럿 시점
    spinDegrees = 18.0,        -- 낙하하며 도는 각도 (착지할 때 플레이어를 본다)
    landOffset = FVector(0, 0, 0), -- 이 액터 기준 착지 지점
    approachSound = "Cinematics/MechaFallV2/MechaDropApproach.wav",
    impactSound = "Cinematics/MechaFallV2/MechaDropImpact.wav",
    impactVolume = 0.8,
    impactRadius = 14.0,        -- 착지 충격파 반경 (적이 날아가는 범위)
    impactDamage = 60,          -- 착지 충격파 raw 피해 (× 메카 AttackPower)
    impactShake = 1.4,
    heroHold = 5.0,             -- 착지 자세(주먹으로 땅 짚기)로 버티는 시간 (mecha_ai_controls 즈음 일어선다)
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
local invulnerable              -- { asc, handle } 컷씬·시네마틱 무적
local cinematic                 -- { camera, letterbox, timer } 강하 시네마틱
local startYaw, endYaw = 0.0, 0.0
local heroTimer = -1.0
local pending = {}              -- { at = 남은 시간, fn = 함수 } 착지 연출 예약

local StartDropCamera,FinishDropCamera,StartCloudLayer,UpdateDropCamera,SkipDrop
local dropGround,dropEye,dropEyeRotation,dropPilotEye
local dropImpactCount=0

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
    player:StopMovement()
    dropGround=EnemyCore.GroundAt(obj.Location+CONFIG.landOffset)
    StartDropCamera()
end

local function EndInvulnerable()
    if invulnerable then pcall(function() invulnerable.asc:RemoveEffect(invulnerable.handle) end) end
    invulnerable = nil
end

-- StartWarning에서도 같은 카메라를 유지한다.
local function StartCinematic(ground) StartDropCamera() end
local function EndCinematic() FinishDropCamera() end
local function UpdateCinematic(dt) UpdateDropCamera(dt) end

local function StartWarning()
    phase, timer = "warn", 0.0
    local ground = dropGround
    EnemyCore.ShowTelegraph(ground, CONFIG.impactRadius, CONFIG.warnTime + CONFIG.fallTime, CONFIG.ringColor, true) -- 착지 지점 표시 (공격 예고 아님)
    landing = ground
    Radio.Say("drop_warn")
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
        EndCinematic()
        EndInvulnerable()
        return
    end
    landing = landing + FVector(0, 0, HalfHeight() + 0.05)
    top = landing + away * CONFIG.approach + FVector(0, 0, CONFIG.height)
    if dialogue then dialogue:Play("backup") end
    mecha:SetMechaDropBoost(true, (landing - top):Normalize())
    mecha:SetDropPreviewFists(true);
    pcall(function() mecha:SetMechaDropPose(1.0, 0.0) end)
    StartCloudLayer()
    print("[MechaDrop] SHOULDER, actual PlayerMecha, yaw="..endYaw)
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
    if dropImpactCount>0 then return end
    dropImpactCount=1
    print("[MechaDrop] IMPACT count=1 yaw="..endYaw)
    phase = "ready"
    obj:StopAudio()
    PlaySound2D(CONFIG.impactSound, CONFIG.impactVolume, 1.0, true)
    print("[MechaDrop] LANDING_AUDIO once volume=" .. CONFIG.impactVolume)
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
                print("[MechaDrop] deferred landing impact delivered once")
            end
        end)
    end
    print("[MechaDrop] landed")
    Radio.Say("drop_landed")
    if dialogue then dialogue:AfterLanding() end   -- 관제 착지 확인 뒤에 기체 AI
    if not cinematic then SetValue("MechaDropMusicReady", 1) end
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
    mecha:SetDropPreviewFists(false)
    SetValue("MechaBoardPrompt", 0)
    SetValue("MechaBoarded", 1)
    SetValue("PlayerCanInteract", 0)
    print("[MechaDrop] boarded " .. mecha.Name)
    Radio.Say("drop_boarded")
    -- 조종사는 메카 안으로 들어간다: 보병 플레이어(무기·HUD·체력 스크립트 포함)를 없앤다
    if player and player:IsValid() and player.UUID ~= mecha.UUID then player:Destroy() end
end

-- Camera state exists only after the real capture-complete trigger.
local dropFog
local dropClouds={}
local dropPilotShot=false
local function Smooth(x) x=math.max(0,math.min(1,x));return x*x*(3-2*x) end
local function Look(from,to)
    local d=to-from
    return FRotator(math.deg(math.atan(-d.z,math.sqrt(d.x*d.x+d.y*d.y))),math.deg(math.atan(d.y,d.x)),0)
end
local function ClearClouds()
    if dropFog and dropFog:IsValid() then dropFog:SetDropPreviewFog(0,0);dropFog:Destroy() end
    dropFog=nil
    for _,a in ipairs(dropClouds) do if a and a:IsValid() then a:Destroy() end end
    dropClouds={}
end
StartDropCamera=function()
    if cinematic then return end
    local p=GetPlayerPawn()
    dropEye,dropEyeRotation=p:GetDropPreviewEye()
    dropPilotEye=dropEye
    -- If the pilot is under the pad, move only the cinematic camera to a readable vantage.
    local offset=Horizontal(dropEye-dropGround)
    if offset:Length()<6 then
        if offset:Length()<.1 then
            local yaw=math.rad(dropEyeRotation.yaw)
            offset=FVector(-math.cos(yaw),-math.sin(yaw),0)
        end
        dropPilotEye=dropGround+offset:Normalize()*7+FVector(0,0,math.max(1.6,dropEye.z-dropGround.z))
    end
    local camera=SpawnActor('ACameraActor',dropEye,dropEyeRotation,{name='MechaDropCamera'})
    if not camera then
        print('[MechaDrop] cinematic camera failed')
        After(CONFIG.cutsceneTime+CONFIG.warnTime+CONFIG.fallTime+CONFIG.cinematicHold,EndInvulnerable)
        return
    end
    camera:SetDropPreviewFOV(76)
    cinematic={camera=camera,timer=-1}
    SetValue('CinematicActive',1)
    SetViewTargetWithBlend(camera,0)
    local w=CreateWidget(CONFIG.letterboxWidget)
    -- 무전 자막(RadioDirector, Z 70) 아래에 깐다: 레터박스 바 위에 자막이 보이게
    if w then cinematic.letterbox=w;w:AddToViewport(65) end
    obj:PlayAudio(CONFIG.approachSound)
    print('[MechaDrop] CUTSCENE capture='..GetGameValue('DropZoneCaptured',0)..' ground='..tostring(dropGround)..' pilot='..tostring(dropEye))
end
FinishDropCamera=function(restorePlayer)
    if dialogue then dialogue:Shutdown() end
    if mecha and mecha:IsValid() then mecha:SetMechaDropBoost(false, FVector()) end
    if restorePlayer ~= false and dropImpactCount > 0 then
        SetValue("MechaDropMusicReady", 1)
    end
    if not cinematic then return end
    local camera,letterbox=cinematic.camera,cinematic.letterbox
    cinematic=nil
    ClearClouds()
    if letterbox then pcall(function()if letterbox:IsValid() then letterbox:RemoveFromViewport() end end) end
    SetValue('CinematicActive',0)
    if restorePlayer~=false then
        local player=GetPlayerPawn()
        if player and player:IsValid() then SetViewTargetWithBlend(player,CONFIG.cinematicBlendBack) end
        After(CONFIG.cinematicBlendBack+.1,function()if camera:IsValid() then camera:Destroy() end end)
        After(CONFIG.invulnerableGrace,EndInvulnerable)
        print('[MechaDrop] RESTORED impacts='..dropImpactCount)
    else
        if camera:IsValid() then camera:Destroy() end
    end
end
StartCloudLayer=function()
    dropFog=SpawnActor('AExponentialHeightFogActor',dropGround+FVector(0,0,65),FRotator(),{name='MechaDropCloudFog'})
    if dropFog then dropFog:SetDropPreviewFog(.042,.94) end
    for i=1,8 do
        local a=i*2.39996
        local yaw=math.rad(endYaw)
        local f=FVector(math.cos(yaw),math.sin(yaw),0)
        local right=FVector(-f.y,f.x,0)
        local p=landing-f*12+f*(math.cos(a)*7)+right*(math.sin(a)*6)+FVector(0,0,62+(i%3)*5)
        local fx=EnemyCore.SpawnFx('Particles/MechaDropPreviewCloud.particle',p,nil,3.0)
        if fx then dropClouds[#dropClouds+1]=fx end
    end
end
UpdateDropCamera=function(dt)
    if not cinematic then return end
    local camera=cinematic.camera
    if not camera:IsValid() then FinishDropCamera();return end
    local eye=dropPilotEye
    local target=dropGround+FVector(0,0,1.5)
    local roll=0
    if phase=='cutscene' then
        local q=Smooth(timer/CONFIG.cutsceneTime)
        eye=dropEye+(dropPilotEye-dropEye)*q+FVector(0,.025*math.sin(timer*11),.016*math.sin(timer*15))
        target=dropGround+FVector(0,0,1.2)
        roll=-1.5*math.sin(q*2.5)
        camera:SetDropPreviewFOV(76)
    elseif phase=='warn' then
        local q=Smooth(timer/CONFIG.warnTime)
        target=dropGround+FVector(0,0,1.2+(CONFIG.height-1.2)*q)
        camera:SetDropPreviewFOV(76+4*q)
    elseif phase=='fall' and mecha and mecha:IsValid() then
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
            if dropFog and dropFog:IsValid() then
                local clear=Smooth((timer-.55)/.83)
                local pulse=.028*math.exp(-((timer-.72)/.16)^2)
                dropFog:SetDropPreviewFog(.042*(1-clear)+pulse,.94-.35*clear)
            end
            return
        else
            if dropFog and dropFog:IsValid() then dropFog:SetDropPreviewFog(0,0) end
            target=mecha.Location+FVector(0,0,.4)
            camera:SetDropPreviewFOV(80)
            if not dropPilotShot then
                print('[MechaDrop] PILOT VIEW remainingFall='..(CONFIG.fallTime-timer))
            end
            dropPilotShot=true
        end
    elseif phase=='ready' then
        target=dropGround+FVector(0,0,1.8)
        cinematic.timer=cinematic.timer<0 and 0 or cinematic.timer+dt
        -- 무전을 듣는 동안 천천히 다가간다
        local push=Smooth(cinematic.timer/CONFIG.cinematicHold)
        eye=dropPilotEye+(target-dropPilotEye)*(CONFIG.cinematicPushIn*push)
        camera:SetDropPreviewFOV(76-6*push)
        local radioDone=GetGameValue('RadioCinematicBusy',0)<1
        if (cinematic.timer>=CONFIG.cinematicHold and radioDone) or cinematic.timer>=CONFIG.cinematicMaxHold then
            FinishDropCamera();return
        end
    end
    camera.Location=eye
    local r=Look(eye,target)
    if phase=='cutscene' then
        local q=Smooth(timer/.55)
        local yawDelta=(r.yaw-dropEyeRotation.yaw+180)%360-180
        r=FRotator(dropEyeRotation.pitch+(r.pitch-dropEyeRotation.pitch)*q,dropEyeRotation.yaw+yawDelta*q,roll)
    end
    camera.Rotation=FRotator(r.pitch,r.yaw,roll)
end
SkipDrop=function()
    if phase=='wait' or phase=='boarded' or not cinematic then return end
    Radio.Clear()   -- 컷신 무전(기다리는 줄 포함)을 같이 건너뛴다
    if dialogue then dialogue:Shutdown() end
    obj:StopAudio()
    if not landing then landing=dropGround end
    if not mecha or not mecha:IsValid() then StartFall() end
    if mecha and mecha:IsValid() and phase~='ready' then Fall(CONFIG.fallTime+1);Land() end
    After(.08,function()if heroTimer>0 and mecha and mecha:IsValid() then mecha:SetDropPreviewFists(true);mecha:SetMechaDropPose(0,1) end end)
    FinishDropCamera()
    print('[MechaDrop] SKIPPED, landing events='..dropImpactCount)
end

function BeginPlay()
    dialogue = DropDialogue.new(obj)
    phase, timer = "wait", 0.0
    mecha, landing, top, heroTimer, pending = nil, nil, nil, -1.0, {}
    dropImpactCount,dropPilotShot=0,false
    dropGround,dropEye,dropEyeRotation,dropPilotEye,dropFog=nil,nil,nil,nil,nil
    dropClouds={}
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
        if heroTimer < 0.0 and mecha and mecha:IsValid() then
            mecha:SetMechaDropPose(0.0,0.0)
            mecha:SetDropPreviewFists(false)
        end
    end
end

function Tick(dt)
    if IsKeyPressed("space") and cinematic then SkipDrop();return end
    if dialogue then dialogue:Tick(dt) end
    UpdatePending(dt)
    if phase == "wait" then
        local player=GetPlayerPawn()
        if GetGameValue(CONFIG.trigger,0)>=1 and GetGameValue("CinematicActive",0)==0
            and GetGameValue("PlayerDead",0)==0 and player and player:IsValid() then
            timer = timer + dt
            if timer >= CONFIG.delay then StartCutscene() end
        else
            timer=0
        end
    elseif phase == "cutscene" then
        timer = timer + dt
        if timer >= CONFIG.cutsceneTime or (timer > 0.3 and IsKeyPressed(CONFIG.cutsceneSkipKey)) then
            StartWarning()
        end
    elseif phase == "warn" then
        timer = timer + dt
        if timer >= CONFIG.warnTime then StartFall() end
    elseif phase == "fall" then
        if not mecha or not mecha:IsValid() then phase = "boarded";EndCinematic();EndInvulnerable();return end
        if Fall(dt) then Land() end
    elseif phase == "ready" then
        if not mecha or not mecha:IsValid() then
            phase = "boarded"
            SetValue("MechaBoardPrompt", 0)
            EndCinematic()
            EndInvulnerable()
            return
        end
        local player = GetPlayerPawn()
        local near = player and player:IsValid() and player.UUID ~= mecha.UUID
            and GetGameValue("PlayerDead", 0) < 1
            and Horizontal(player.Location - mecha.Location):Length() <= CONFIG.boardRadius
            and math.abs(player.Location.z - mecha.Location.z) <= 4.0
        SetValue("MechaBoardPrompt", near and not cinematic and 1 or 0)
        if near and not cinematic and IsKeyPressed(CONFIG.boardKey) then Board(player) end
    end
    UpdateCinematic(dt)
end

function EndPlay()
    if dialogue then dialogue:Shutdown() end
    if mecha and mecha:IsValid() then mecha:SetMechaDropBoost(false, FVector()) end
    FinishDropCamera(false)
    ClearClouds()
    EndInvulnerable()
    if mecha and mecha:IsValid() then mecha:SetDropPreviewFists(false) end
    SetValue("MechaBoardPrompt",0)
end
