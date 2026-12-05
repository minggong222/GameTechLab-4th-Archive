-- ACharacter용 FPS 조작 / Mark23 애니메이션.
-- 씬: CapsuleComponent 직속 CameraComponent와 SkeletalMeshComponent를 사용한다.
-- Mark23는 씬에 지정한다. 전신 ShadowBodyMesh는 Lua에서 생성/재사용한다.
-- 카메라: bExternalInputManaged=true, bUsePawnControlRotation=false.
-- 캐릭터: bUseControllerRotationPitch/Yaw=true. Tick에서 pitch를 카메라로 옮긴다.
local config = {
    -- 스크립트의 거리/속도는 m, m/s. CharacterMovement API에 넘길 때만 cm/s로 변환한다.
    walkSpeed = 3.5,
    sprintSpeed = 6.0,
    cameraComponentName = "UCameraComponent_0", -- 에디터에서 추가한 카메라 이름.
    maxPitch = 89.0,
    magazineSize = 30,
    reloadDuration = 1.5,
    fireInterval = 0.1,
    shotRange = 100.0,
    weaponComponentName = "SkeletalMeshComponent",
    weaponForwardOffset = 0.45,
    weaponVerticalOffset = -1.6, -- cm로 베이크된 메시 피벗을 0.01 스케일에 맞춰 보정한다.
    animationFolder = "Content/FBX/Mark23/",
    animationBlend = 0.08,
    shotBlend = 0.025,
    muzzleFlashComponentName = "MuzzleFlash",
    muzzleFlashAsset = "Content/Particle/MuzzleFlash.particle",
    muzzleFlashBone = "main_j",
    muzzleFlashOffset = FVector(22.5, -0.3, 9.0), -- Mark23 본 로컬 cm. 총열 끝보다 약 1cm 앞.
    muzzleFlashScale = FVector(35.0, 35.0, 35.0), -- 부모 Scale 0.01을 포함하면 월드 Scale 0.35.
    bodyComponentName = "ShadowBodyMesh",
    bodyMeshAsset = "FBX/FPSPlayer/FPSPlayer.fbx.bin",
    bodyLocation = FVector(0.0, 0.0, -1.0), -- 캡슐 중심에서 발 위치로 보정.
    bodyScale = FVector(0.01, 0.01, 0.01),
    bodyAnimationFolder = "Content/FBX/FPSPlayer/",
    upperBodyBone = "mixamorig:Spine",
    locomotionBlendSpeed = 12.0,
}

local state = script_state
local ready, hasCamera = false, false
local viewTargetAssigned = false
local weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
local cameraComponent = nil
local bodyGraph = nil
local muzzleFlash = nil

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(value, maximum))
end

local function logAmmo(action)
    print(string.format("[FPS Gun] %s | %d/%d", action, state.ammo, config.magazineSize))
end

local function graphAvailable()
    if weaponGraph and not weaponGraph:IsValid() then
        weaponGraph, weaponMachine = nil, nil
        print("[FPS Anim] 그래프가 해제되었습니다. 사격/재장전은 타이머로 처리합니다.")
    end
    return weaponGraph ~= nil
end

local function updateWeaponTransform()
    if not hasCamera or not cameraComponent:IsValid()
        or not weaponMesh or not weaponMesh:IsValid() then return end
    local pitch = math.rad(state.pitch)
    local yaw = math.rad(cameraComponent.Rotation.yaw)
    local forward = FVector(math.cos(pitch) * math.cos(yaw),
        math.cos(pitch) * math.sin(yaw), -math.sin(pitch))
    local up = FVector(math.sin(pitch) * math.cos(yaw),
        math.sin(pitch) * math.sin(yaw), math.cos(pitch))
    weaponMesh.Location = cameraComponent.Location
        + forward * config.weaponForwardOffset + up * config.weaponVerticalOffset
    weaponMesh.Rotation = FRotator(state.pitch, cameraComponent.Rotation.yaw, 0.0)
end

local function updateCamera()
    if not hasCamera or not cameraComponent:IsValid() then return end
    local rotation = obj.Rotation
    state.pitch = clamp(state.pitch + rotation.pitch, -config.maxPitch, config.maxPitch)
    obj.Rotation = FRotator(0.0, rotation.yaw, 0.0)
    -- Location은 쓰지 않는다. 에디터/PIE에서 조정한 X/Y/Z를 그대로 유지한다.
    local cameraRotation = cameraComponent.Rotation
    cameraComponent.Rotation = FRotator(state.pitch, cameraRotation.yaw, cameraRotation.roll)
    updateWeaponTransform()
end

local function completeReload()
    state.ammo = config.magazineSize
    state.reloadRemaining = 0.0
    state.reloading = false
    logAmmo("RELOAD 완료")
end

local function setBodyBool(name, value)
    if bodyGraph and bodyGraph:IsValid() then bodyGraph:SetBool(name, value) end
end

local function setupBodyAnimation()
    bodyGraph = nil
    local graph
    local success, message = pcall(function()
        -- 씬에 전신 컴포넌트가 없어도 생성한다. 재로드에서는 같은 이름을 재사용한다.
        local mesh = obj:EnsureSkeletalMeshComponent(config.bodyComponentName, config.bodyMeshAsset, {
            Parent = "CapsuleComponent", Location = config.bodyLocation, Scale = config.bodyScale,
            HiddenInGame = true, CastShadow = true, CastHiddenShadow = true,
        })
        assert(mesh and mesh:IsValid(), "전신 스켈레탈 메시 생성 실패")
        -- Mark23 그래프와 다른 SkeletalMeshComponent에 연결한다.
        graph = obj:CreateAnimGraph(config.bodyComponentName)
        local clips = {
            Idle = "Idle_1__mixamo_com", Forward = "Run_Forward_mixamo_com",
            Backward = "Run_Backward_mixamo_com", Left = "Run_Left_mixamo_com",
            Right = "Run_Right_mixamo_com", Pistol = "Pistol_Idle_mixamo_com",
            Shoot = "Shooting_1__mixamo_com", Reload = "Reload_mixamo_com",
        }
        local sequences = {}
        for name, file in pairs(clips) do
            local path = config.bodyAnimationFolder .. file .. ".anim.bin"
            local sequence = graph:LoadSequence(path)
            assert(sequence and sequence.Length > 0.0, "시퀀스 로드 실패: " .. path)
            -- Run은 한 사이클에 약 240cm 이동한다. 이동은 캡슐에 맡기고 포즈는 제자리 재생.
            sequence.ForceRootLock = true
            sequences[name] = sequence
        end
        local function loop(name)
            return graph:SequencePlayer(sequences[name], { Loop = true })
        end
        local forwardBack = graph:TwoWayBlend(loop("Forward"), loop("Backward"), "BodyBackward")
        local leftRight = graph:TwoWayBlend(loop("Left"), loop("Right"), "BodyRight")
        local directional = graph:TwoWayBlend(forwardBack, leftRight, "BodyStrafe")
        for _, node in ipairs({ forwardBack, leftRight, directional }) do
            graph:SetTwoWayBlendSync(node, true)
        end
        local locomotion = graph:TwoWayBlend(loop("Idle"), directional, "BodyMoving")

        local machine = graph:StateMachine()
        local shootA = graph:SequencePlayer(sequences.Shoot, { Loop = false })
        local shootB = graph:SequencePlayer(sequences.Shoot, { Loop = false })
        local reloadPose = graph:SequencePlayer(sequences.Reload, {
            Loop = false, PlayRate = sequences.Reload.Length / config.reloadDuration,
        })
        local consumeShot = { OnEnter = { Bool = "BodyShot", Value = false } }
        local idle = machine:AddState("PistolIdle", loop("Pistol"))
        local shotStateA = machine:AddState("ShootingA", shootA, consumeShot)
        local shotStateB = machine:AddState("ShootingB", shootB, consumeShot)
        local reload = machine:AddState("Reload", reloadPose, {
            OnEnter = function(anim)
                anim:SetBool("BodyReload", false)
                anim:SetBool("BodyShot", false)
            end,
        })
        local normal, fast = { Crossfade = config.animationBlend }, { Crossfade = config.shotBlend }
        -- Mark23가 Reload에 진입할 때 요청을 보낸다. 마지막 탄도 Shooting을 먼저 재생한다.
        for _, from in ipairs({ idle, shotStateA, shotStateB }) do
            machine:AddTransition(from, reload, { Bool = "BodyReload" }, normal)
        end
        machine:AddTransition(idle, shotStateA, { Bool = "BodyShot" }, fast)
        machine:AddTransition(shotStateA, shotStateB, { Bool = "BodyShot" }, fast)
        machine:AddTransition(shotStateB, shotStateA, { Bool = "BodyShot" }, fast)
        machine:AddTransition(shotStateA, idle, { Finished = true }, normal)
        machine:AddTransition(shotStateB, idle, { Finished = true }, normal)
        machine:AddTransition(reload, idle, { Finished = true }, normal)
        machine:SetInitialState(idle)

        local pose = graph:LayeredBoneBlend(locomotion, machine,
            config.upperBodyBone, "BodyUpperAlpha", true)
        graph:SetFloat("BodyUpperAlpha", 1.0)
        graph:SetFloat("BodyBackward", 0.0)
        graph:SetFloat("BodyRight", 1.0)
        graph:SetFloat("BodyStrafe", 0.0)
        graph:SetFloat("BodyMoving", 0.0)
        graph:SetBool("BodyShot", false)
        graph:SetBool("BodyReload", state.reloading)
        graph:SetRoot(pose)
        bodyGraph = graph
    end)
    if not success then
        if graph and graph:IsValid() then graph:Reset() end
        print("[FPS Body] 구성 실패: " .. tostring(message))
    else
        print("[FPS Body] 하체 로코모션 / 상체 PistolIdle·Shooting·Reload / 그림자 전용 연결 완료")
    end
end

local function updateBodyAnimation(dt)
    if not bodyGraph then return end
    if not bodyGraph:IsValid() then
        bodyGraph = nil
        print("[FPS Body] 그래프가 해제되었습니다. 스크립트를 재로드하세요.")
        return
    end
    local velocity, yaw = obj.Velocity, math.rad(obj.Rotation.yaw)
    local forward = velocity.x * math.cos(yaw) + velocity.y * math.sin(yaw)
    local right = -velocity.x * math.sin(yaw) + velocity.y * math.cos(yaw)
    local speed = math.sqrt(forward * forward + right * right)
    -- 정지할 때 방향 가중치는 유지해 다음 이동 시 반대 포즈를 잠깐 섞지 않는다.
    if speed > 0.02 then
        bodyGraph:SetFloat("BodyBackward", forward < 0.0 and 1.0 or 0.0)
        bodyGraph:SetFloat("BodyRight", right >= 0.0 and 1.0 or 0.0)
        bodyGraph:SetFloat("BodyStrafe", math.abs(right) / (math.abs(forward) + math.abs(right)))
    end
    local target = speed > 0.02 and clamp(speed / config.walkSpeed, 0.0, 1.0) or 0.0
    local current = bodyGraph:GetFloat("BodyMoving")
    bodyGraph:SetFloat("BodyMoving", current + (target - current)
        * (1.0 - math.exp(-config.locomotionBlendSpeed * dt)))
end

local function setupWeaponAnimation()
    weaponGraph, weaponMachine = nil, nil
    weaponMesh = GetComponentByName(config.weaponComponentName)
    if not weaponMesh or not weaponMesh:IsValid() then
        print("[FPS Anim] SkeletalMeshComponent가 없습니다. 씬의 메시 컴포넌트를 확인하세요.")
        return
    end
    updateWeaponTransform()

    -- 카메라가 없어도 그래프는 구성한다. 카메라 오류가 애니메이션까지 막지 않는다.
    local graph
    local success, message = pcall(function()
        graph = obj:CreateAnimGraph()
        local sequences = {}
        for _, name in ipairs({ "Draw", "Idle", "Shoot", "Reload", "Hide" }) do
            local path = config.animationFolder .. "Mark23_" .. name .. ".anim.bin"
            sequences[name] = graph:LoadSequence(path)
            assert(sequences[name] and sequences[name].Length > 0.0,
                "애니메이션 로드 실패: " .. path)
        end

        local drawPose = graph:SequencePlayer(sequences.Draw, { Loop = false })
        local idlePose = graph:SequencePlayer(sequences.Idle, { Loop = true })
        local shotA = graph:SequencePlayer(sequences.Shoot, { Loop = false })
        local shotB = graph:SequencePlayer(sequences.Shoot, { Loop = false })
        local reloadPose = graph:SequencePlayer(sequences.Reload, {
            Loop = false, PlayRate = sequences.Reload.Length / config.reloadDuration,
        })
        local hidePose = graph:SequencePlayer(sequences.Hide, { Loop = false })
        local machine = graph:StateMachine()
        local function consumeShot(anim) anim:SetBool("ShotRequested", false) end
        local draw = machine:AddState("Draw", drawPose)
        local idle = machine:AddState("Idle", idlePose)
        local shootA = machine:AddState("ShootA", shotA, { OnEnter = consumeShot })
        local shootB = machine:AddState("ShootB", shotB, { OnEnter = consumeShot })
        local reload = machine:AddState("Reload", reloadPose, {
            OnEnter = function(anim)
                anim:SetBool("ReloadRequested", false)
                anim:SetBool("ShotRequested", false)
                state.reloadRemaining = config.reloadDuration
                setBodyBool("BodyReload", true)
            end,
            -- Reload의 유일한 탈출 조건은 재생 완료다.
            OnExit = completeReload,
        })
        local hide = machine:AddState("Hide", hidePose)
        local hidden = machine:AddState("Hidden", hidePose, { ResetOnEntry = false })
        local normal = { Crossfade = config.animationBlend }
        local fast = { Crossfade = config.shotBlend }

        machine:AddTransition(draw, idle, { Finished = true }, normal)
        -- 마지막 탄의 발사 애니메이션이 자동 재장전보다 먼저 재생된다.
        machine:AddTransition(idle, shootA, { Bool = "ShotRequested" }, fast)
        machine:AddTransition(idle, reload, function(anim)
            return anim:GetBool("ReloadRequested") and not anim:GetBool("ShotRequested")
        end, normal)
        machine:AddTransition(idle, hide, function(anim)
            return not anim:GetBool("Equipped") and not anim:GetBool("ShotRequested")
                and not anim:GetBool("ReloadRequested")
        end, normal)
        for _, pair in ipairs({ { shootA, shootB, shotA }, { shootB, shootA, shotB } }) do
            local from, other, player = pair[1], pair[2], pair[3]
            machine:AddTransition(from, other, { Bool = "ShotRequested" }, fast)
            machine:AddTransition(from, reload, function(anim)
                return player.IsFinished and anim:GetBool("ReloadRequested")
            end, normal)
            machine:AddTransition(from, idle, function(anim)
                return player.IsFinished and not anim:GetBool("ReloadRequested")
                    and not anim:GetBool("ShotRequested")
            end, normal)
        end
        machine:AddTransition(reload, idle, { Finished = true }, normal)
        machine:AddTransition(hide, hidden, { Finished = true }, { Crossfade = 0.0 })
        machine:AddTransition(hidden, draw, { Bool = "Equipped" }, normal)
        graph:SetBool("Equipped", state.weaponEquipped)
        graph:SetBool("ShotRequested", false)
        graph:SetBool("ReloadRequested", state.reloading)
        -- 숨긴 채 재로드했으면 Hide를 끝까지 재생한 뒤 마지막 포즈를 유지한다.
        machine:SetInitialState(state.weaponEquipped and draw or hide)
        graph:SetRoot(machine)
        weaponGraph, weaponMachine = graph, machine
    end)
    if not success then
        -- 불완전한 그래프의 콜백을 남기지 않는다. 메시 핸들은 배치 갱신용으로 유지한다.
        if graph and graph:IsValid() then graph:Reset() end
        print("[FPS Anim] 구성 실패: " .. tostring(message))
        print("[FPS Anim] 메시 에셋/AnimBlueprintPath/애니메이션 경로를 확인하세요.")
    else
        print("[FPS Anim] Draw / Idle / Shoot / Reload / Hide 연결 완료")
    end
end

local function setupMuzzleFlash()
    muzzleFlash = nil
    local success, message = pcall(function()
        muzzleFlash = obj:EnsureParticleSystemComponent(config.muzzleFlashComponentName,
            config.muzzleFlashAsset, config.weaponComponentName, {
                Socket = config.muzzleFlashBone,
                Location = config.muzzleFlashOffset,
                Scale = config.muzzleFlashScale,
            })
        assert(muzzleFlash and muzzleFlash:IsValid(), "머즐 플래시 컴포넌트 생성 실패")
    end)
    if not success then
        muzzleFlash = nil
        print("[FPS FX] MuzzleFlash 구성 실패: " .. tostring(message))
    end
end

local function canUseWeapon()
    if not hasCamera or not state.weaponEquipped or state.reloading then return false end
    if not graphAvailable() then return true end
    local current = weaponMachine.CurrentState
    return current == "Idle" or current == "ShootA" or current == "ShootB"
end

local function startReload()
    if state.reloading or state.ammo >= config.magazineSize then return end
    state.reloading = true
    state.reloadRemaining = config.reloadDuration
    if graphAvailable() then
        weaponGraph:SetBool("ReloadRequested", true)
    else
        setBodyBool("BodyReload", true)
    end
    logAmmo("RELOAD 시작")
end

local function fire()
    if not canUseWeapon() or state.fireCooldown > 0.0 then return end
    if state.ammo <= 0 then startReload(); return end

    local actorYaw = math.rad(obj.Rotation.yaw)
    local pitch = math.rad(state.pitch)
    local yaw = actorYaw + math.rad(cameraComponent.Rotation.yaw)
    local direction = FVector(math.cos(pitch) * math.cos(yaw),
        math.cos(pitch) * math.sin(yaw), -math.sin(pitch))
    -- 카메라는 캡슐 직속이다. 상대 위치를 몸체 Yaw로 돌려 월드 원점을 구한다.
    local offset = cameraComponent.Location
    local origin = obj.Location + FVector(
        offset.x * math.cos(actorYaw) - offset.y * math.sin(actorYaw),
        offset.x * math.sin(actorYaw) + offset.y * math.cos(actorYaw), offset.z)
    -- Raycast는 자기 액터를 제외하고 (명중 위치, 법선)을 반환한다.
    -- 엔진 Raycast는 무한 거리이므로 Lua에서 사거리 밖의 명중을 버린다.
    local impact = Raycast(origin, direction)
    local inRange = impact ~= nil and (impact - origin):Length() <= config.shotRange
    local destination = inRange and impact or (origin + direction * config.shotRange)
    state.ammo = state.ammo - 1
    state.fireCooldown = config.fireInterval
    if graphAvailable() then weaponGraph:SetBool("ShotRequested", true) end
    setBodyBool("BodyShot", true)
    if muzzleFlash and muzzleFlash:IsValid() then muzzleFlash:Activate(true) end
    print(string.format("[FPS Gun] FIRE %s | %d/%d | %s -> %s",
        inRange and "HIT" or "MISS", state.ammo, config.magazineSize,
        tostring(origin), tostring(destination)))
    if state.ammo == 0 then startReload() end
end

local function updateWeapon(dt)
    local animated = graphAvailable()
    state.fireCooldown = math.max(0.0, state.fireCooldown - dt)
    if state.reloading then
        -- 그래프가 있으면 Reload 재생 완료 콜백이 탄창을 채운다.
        -- 그래프가 없는 경우에만 타이머로 완료한다.
        if not animated then
            state.reloadRemaining = math.max(0.0, state.reloadRemaining - dt)
            if state.reloadRemaining == 0.0 then completeReload() end
        end
        return
    end
    if IsKeyPressed("H") then
        state.weaponEquipped = not state.weaponEquipped
        if animated then weaponGraph:SetBool("Equipped", state.weaponEquipped) end
        print(state.weaponEquipped and "[FPS Gun] 무기 꺼내기" or "[FPS Gun] 무기 넣기")
    end
    if IsKeyPressed("R") and canUseWeapon() then startReload() end
    if IsLeftMouseButtonPressed() then fire() end
end

local function initialize()
    ready = false
    hasCamera, viewTargetAssigned = false, false
    cameraComponent = nil
    weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
    bodyGraph = nil
    muzzleFlash = nil
    state.ammo = math.floor(clamp(tonumber(state.ammo) or config.magazineSize,
        0, config.magazineSize))
    state.fireCooldown = math.max(0.0, tonumber(state.fireCooldown) or 0.0)
    state.reloadRemaining = math.max(0.0, tonumber(state.reloadRemaining) or 0.0)
    state.reloading = state.reloadRemaining > 0.0
    if state.weaponEquipped == nil then state.weaponEquipped = true end
    -- 이전 스크립트 버전이 만들었던 디버그 액터와 별도 무기만 정리한다.
    for _, entry in ipairs(state.shotDebug or {}) do
        if entry.actor and entry.actor:IsValid() then entry.actor:Destroy() end
    end
    state.shotDebug = nil
    if state.weaponActor and state.weaponActor:IsValid() and state.weaponActor ~= obj then
        state.weaponActor:Destroy()
    end
    state.weaponActor = nil

    if not obj:HasComponent("UCharacterMovementComponent")
        or not obj:HasComponent("UCapsuleComponent") then
        print("[FPS] ACharacter의 Capsule/CharacterMovement가 필요합니다.")
        return
    end
    cameraComponent = GetComponentByName(config.cameraComponentName)
        or GetComponentByName("CameraComponent")
    hasCamera = obj:HasComponent("UCameraComponent")
        and cameraComponent ~= nil and cameraComponent:IsValid()
    local rotation = obj.Rotation
    local initialPitch = hasCamera and cameraComponent.Rotation.pitch or rotation.pitch
    state.pitch = clamp(tonumber(state.pitch) or initialPitch, -config.maxPitch, config.maxPitch)
    if hasCamera then
        -- initialize에서는 저장된 pitch에 몸체 pitch를 다시 더하지 않는다.
        obj.Rotation = FRotator(0.0, rotation.yaw, 0.0)
        updateCamera()
    else
        print("[FPS] 카메라 이름을 확인하세요: " .. config.cameraComponentName
            .. " / CameraComponent. 애니메이션만 구성하고 사격은 중지합니다.")
    end
    setupBodyAnimation()
    setupWeaponAnimation()
    setupMuzzleFlash()
    ready = true
    print("[FPS] WASD: 이동 / 마우스: 시점 / Shift: 달리기")
    print("[FPS] 좌클릭: 단발 사격 / R: 재장전 / H: 무기 넣기·꺼내기")
end

function BeginPlay()
    state.pitch = nil
    state.ammo = config.magazineSize
    state.reloadRemaining = 0.0
    state.reloading = false
    state.fireCooldown = 0.0
    state.weaponEquipped = true
    initialize()
end

function OnReload()
    initialize()
end

function Tick(dt)
    if not ready or dt <= 0.0 then return end
    updateCamera()
    -- CharacterMovement.MaxWalkSpeed는 cm/s이며 내부에서 월드 단위(m/s)로 변환한다.
    local speedMeters = IsKeyDown("shift") and config.sprintSpeed or config.walkSpeed
    obj:SetMaxWalkSpeed(speedMeters * 100.0)
    updateBodyAnimation(dt)
    updateWeapon(dt)
    -- 플레이 시작 시 컨트롤러 생성이 BeginPlay보다 늦어도 다음 Tick에서 적용된다.
    if hasCamera and not viewTargetAssigned then
        viewTargetAssigned = SetViewTargetWithBlend(obj, 0.0)
    end
end

function EndPlay()
    if muzzleFlash and muzzleFlash:IsValid() then muzzleFlash:Deactivate() end
    ready, hasCamera = false, false
    weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
    cameraComponent = nil
    bodyGraph = nil
    muzzleFlash = nil
end
