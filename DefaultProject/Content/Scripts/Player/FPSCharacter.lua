-- ACharacter용 FPS 조작 / M4·Mark23 무기 교체.
-- 씬: CapsuleComponent 직속 CameraComponent와 SkeletalMeshComponent를 사용한다.
-- 같은 손·무기 컴포넌트의 메시와 애니메이션을 교체한다. 전신 메시는 사용하지 않는다.
-- 카메라: bExternalInputManaged=true, bUsePawnControlRotation=false.
-- 캐릭터: bUseControllerRotationPitch/Yaw=true. Tick에서 pitch를 카메라로 옮긴다.
-- 사격: WeaponTrace(Weapon 채널)로 맞은 액터를 찾고, "Enemy" 태그면 Combat.ApplyDamage(GAS)로 피해를 준다.
-- HUD용 게임 값: PlayerAmmo / PlayerMagazineSize / PlayerReloading / PlayerWeapon (1=M4, 2=Mark23) — PlayerHUD.lua가 읽는다.
local Combat = require("GAS/Combat")

local config = {
    -- 스크립트의 거리/속도는 m, m/s. CharacterMovement API에 넘길 때만 cm/s로 변환한다.
    walkSpeed = 3.5,
    sprintSpeed = 6.0,
    crouchSpeed = 1.75, -- m/s. 웅크린 동안 달리기보다 우선한다.
    crouchHalfHeight = 0.6, -- 캡슐 로컬 반높이(m). 실제 충돌 크기도 줄인다.
    jumpSpeed = 4.2, -- m/s. 낮추면 점프 높이가 줄어든다.
    cameraComponentName = "UCameraComponent_0", -- 에디터에서 추가한 카메라 이름.
    maxPitch = 89.0,
    reloadDuration = 1.5,
    fireInterval = 0.1,
    automatic = false, -- true면 누르고 있는 동안 fireInterval마다 연사한다.
    damage = 1, -- 한 발 피해 (GAS: × 플레이어 AttackPower).
    targetTag = "Enemy",
    shotRange = 100.0,
    shotDebugDuration = 1.5, -- 발사 당시 총구부터 명중점/사거리 끝까지 표시한다.
    weaponComponentName = "SkeletalMeshComponent",
    weaponForwardOffset = 0.45,
    weaponVerticalOffset = -1.6, -- cm로 베이크된 메시 피벗을 0.01 스케일에 맞춰 보정한다.
    animationBlend = 0.08,
    shotBlend = 0.025,
    muzzleFlashComponentName = "MuzzleFlash",
    muzzleFlashAsset = "Content/Particle/MuzzleFlash.particle",
    muzzleFlashBone = "main_j",
    muzzleFlashOffset = FVector(22.5, -0.3, 9.0), -- Mark23 본 로컬 cm. 총열 끝보다 약 1cm 앞.
    muzzleFlashScale = FVector(35.0, 35.0, 35.0), -- 부모 Scale 0.01을 포함하면 월드 Scale 0.35.
}

-- 조준 튜닝: 이 로컬 테이블의 값만 바꿔 무기별로 가늠좌/가늠쇠를 맞춘다.
-- offset은 평상시 팔 위치에서 추가로 이동할 거리(m), 카메라 기준 X=앞, Y=오른쪽, Z=위.
-- rotation은 추가 회전(degrees): FRotator(Pitch, Yaw, Roll).
-- autoAlignMuzzle=true이면 이 배치를 기준으로 총구 위치/총열 방향을 화면 중앙선에 자동 보정한다.
-- 완전 조준 시 좌우/높이·총열 방향은 자동 보정이 우선한다. 수동 정렬은 false로 바꾼다.
local aimConfig = {
    normalFOV = 60.0,
    blendSpeed = 14.0, -- 클수록 빠르게 전환. 0이면 즉시 전환.
    minMuzzleDistance = 0.25, -- 완전 조준 시 카메라보다 최소 25cm 앞에 총구를 둔다.
    M4 = {
        autoAlignMuzzle = false,
        muzzleForward = FVector(1.0, 0.0, 0.0), -- 총구 본 로컬의 총열 전방 축.
        fov = 15.0,
        offset = FVector(0.0, -0.054, 0.067),
        rotation = FRotator(-0.1, 0.0, 0.12),
    },
    Mark23 = {
        autoAlignMuzzle = false,
        muzzleForward = FVector(1.0, 0.0, 0.0),
        fov = 45.0,
        offset = FVector(0.0, -0.104, 0.0575),
        rotation = FRotator(0.0, 0.0, 0.125),
    },
}

local weapons = {
    M4 = {
        name = "M4", meshAsset = "FBX/M4/M4.fbx.bin", magazineSize = 30,
        animationFolder = "Content/FBX/M4/", reloadDuration = 1.5, fireInterval = 0.1,
        automatic = true, damage = 1, hudId = 1,
        clips = { Draw = "M4_Draw", Idle = "M4_Idle", Shoot = "M4_Fire",
            Reload = "M4_Reload", Hide = "M4_Holster" },
        muzzleFlashBone = "Main_j",
        muzzleFlashOffset = FVector(60.0, 0.0, 2.0), -- M4 본 로컬 cm. 총열에 맞춰 조절한다.
    },
    Mark23 = {
        name = "Mark23", meshAsset = "FBX/Mark23/Mark23.fbx.bin", magazineSize = 12,
        animationFolder = "Content/FBX/Mark23/", reloadDuration = 1.5, fireInterval = 0.1,
        automatic = false, damage = 2, hudId = 2,
        clips = { Draw = "Mark23_Draw", Idle = "Mark23_Idle", Shoot = "Mark23_Shoot",
            Reload = "Mark23_Reload", Hide = "Mark23_Hide" },
        muzzleFlashBone = "main_j", muzzleFlashOffset = FVector(22.5, -0.3, 9.0),
    },
}

local state = script_state
local ready, hasCamera = false, false
local viewTargetAssigned = false
local weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
local cameraComponent = nil
local muzzleFlash = nil

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(value, maximum))
end

local function logAmmo(action)
    print(string.format("[FPS Gun] %s %s | %d/%d", config.name, action, state.ammo, config.magazineSize))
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
    local right = FVector(-math.sin(yaw), math.cos(yaw), 0.0)
    local aim = aimConfig[state.weaponId] or aimConfig.M4
    local alpha = state.aimAlpha or 0.0
    weaponMesh.Location = cameraComponent.Location
        + forward * (config.weaponForwardOffset + aim.offset.x * alpha)
        + right * (aim.offset.y * alpha)
        + up * (config.weaponVerticalOffset + aim.offset.z * alpha)
    weaponMesh.Rotation = FRotator(state.pitch + aim.rotation.pitch * alpha,
        cameraComponent.Rotation.yaw + aim.rotation.yaw * alpha, aim.rotation.roll * alpha)
    if aim.autoAlignMuzzle and alpha > 0.0 then
        obj:AlignMuzzleToCamera(config.weaponComponentName, cameraComponent.Name,
            config.muzzleFlashBone, config.muzzleFlashOffset, aim.muzzleForward,
            alpha, aimConfig.minMuzzleDistance)
    end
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
        graph = obj:CreateAnimGraph(config.weaponComponentName)
        local sequences = {}
        for _, name in ipairs({ "Draw", "Idle", "Shoot", "Reload", "Hide" }) do
            local path = config.animationFolder .. config.clips[name] .. ".anim.bin"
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
        print("[FPS Anim] " .. config.name .. " Draw / Idle / Shoot / Reload / Hide 연결 완료")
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

local function equipWeapon(id)
    local definition = weapons[id]
    if not definition then return false end
    -- 에셋 로드 실패 시 기존 무기 설정과 탄약은 유지한다.
    local success, mesh = pcall(function()
        return obj:EnsureSkeletalMeshComponent(config.weaponComponentName, definition.meshAsset, {
            Parent = "CapsuleComponent", Scale = FVector(0.01, 0.01, 0.01),
            HiddenInGame = false, CastShadow = false, CastHiddenShadow = false,
        })
    end)
    if not success or not mesh or not mesh:IsValid() then
        state.pendingWeapon = nil
        state.weaponEquipped = true
        if graphAvailable() then weaponGraph:SetBool("Equipped", true) end
        print("[FPS Gun] 무기 교체 실패: " .. tostring(mesh))
        return false
    end
    if muzzleFlash and muzzleFlash:IsValid() then muzzleFlash:Deactivate() end
    if weaponGraph and weaponGraph:IsValid() then weaponGraph:Reset() end
    state.weaponAmmo = state.weaponAmmo or {}
    if state.weaponId and state.ammo ~= nil then state.weaponAmmo[state.weaponId] = state.ammo end
    for key, value in pairs(definition) do config[key] = value end
    state.weaponId, state.pendingWeapon = id, nil
    state.ammo = math.floor(clamp(tonumber(state.weaponAmmo[id]) or config.magazineSize,
        0, config.magazineSize))
    state.reloading, state.reloadRemaining, state.fireCooldown = false, 0.0, 0.0
    state.weaponEquipped = true
    state.aiming, state.aimAlpha = false, 0.0
    if hasCamera and cameraComponent:IsValid() then cameraComponent.FieldOfView = aimConfig.normalFOV end
    weaponMesh = mesh
    setupWeaponAnimation()
    setupMuzzleFlash()
    logAmmo("장착")
    return true
end

local function requestWeapon(id)
    if state.weaponId == id then
        state.pendingWeapon = nil
        state.weaponEquipped = true
        if graphAvailable() then weaponGraph:SetBool("Equipped", true) end
        return
    end
    state.pendingWeapon = id
    state.weaponEquipped = false
    -- 기존 무기의 Hide/Holster가 끝나면 새 메시로 바꾸고 Draw를 재생한다.
    if graphAvailable() then weaponGraph:SetBool("Equipped", false) end
end

local function canUseWeapon()
    if not hasCamera or not state.weaponEquipped or state.reloading or state.pendingWeapon then return false end
    if not graphAvailable() then return true end
    local current = weaponMachine.CurrentState
    return current == "Idle" or current == "ShootA" or current == "ShootB"
end

local function updateAim(dt)
    state.aiming = canUseWeapon() and IsRightMouseButtonDown()
    local target = state.aiming and 1.0 or 0.0
    local blend = aimConfig.blendSpeed <= 0.0 and 1.0 or (1.0 - math.exp(-aimConfig.blendSpeed * dt))
    state.aimAlpha = clamp((state.aimAlpha or 0.0) + (target - (state.aimAlpha or 0.0)) * blend, 0.0, 1.0)
    if math.abs(target - state.aimAlpha) < 0.001 then state.aimAlpha = target end
    if hasCamera and cameraComponent:IsValid() then
        local aim = aimConfig[state.weaponId] or aimConfig.M4
        cameraComponent.FieldOfView = aimConfig.normalFOV + (aim.fov - aimConfig.normalFOV) * state.aimAlpha
    end
    updateWeaponTransform()
end

local function startReload()
    if state.reloading or state.ammo >= config.magazineSize then return end
    state.reloading = true
    state.reloadRemaining = config.reloadDuration
    if graphAvailable() then
        weaponGraph:SetBool("ReloadRequested", true)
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
    -- 머즐 플래시와 같은 본/오프셋을 사용해 애니메이션과 스케일까지 적용된 총구에서 발사한다.
    local origin = obj:GetSocketWorldPosition(config.weaponComponentName,
        config.muzzleFlashBone, config.muzzleFlashOffset)
    -- WeaponTrace는 자기 액터를 제외하고 사거리 안에서 처음 막힌 것({ Position, Normal, Distance, Actor })을 반환한다.
    local hit = WeaponTrace(origin, direction, config.shotRange)
    local inRange = hit ~= nil
    local destination = inRange and hit.Position or (origin + direction * config.shotRange)
    local target = hit and hit.Actor
    local damaged = false
    if target and target:IsValid() and target:HasTag(config.targetTag) and Combat.IsAlive(target) then
        -- 맞은 위치를 넘기면 적이 그 자리에 자기 피격 파티클(hitParticle)을 띄운다
        damaged = Combat.ApplyDamage(obj, target, config.damage, direction, hit.Position) and true or false
    end
    if config.shotDebugDuration > 0.0 then
        DrawDebugLine(origin, destination, inRange and 1.0 or 0.2,
            inRange and 0.2 or 1.0, 0.2, config.shotDebugDuration)
    end
    state.ammo = state.ammo - 1
    state.fireCooldown = config.fireInterval
    if graphAvailable() then weaponGraph:SetBool("ShotRequested", true) end
    if muzzleFlash and muzzleFlash:IsValid() then muzzleFlash:Activate(true) end
    print(string.format("[FPS Gun] %s FIRE %s | %d/%d%s",
        config.name, damaged and "DAMAGE" or (inRange and "HIT" or "MISS"), state.ammo, config.magazineSize,
        damaged and (" -> " .. target.Name) or ""))
    if state.ammo == 0 then startReload() end
end

local function updateWeapon(dt)
    if IsKeyPressed("1") then requestWeapon("M4") end
    if IsKeyPressed("2") then requestWeapon("Mark23") end
    local animated = graphAvailable()
    state.fireCooldown = math.max(0.0, state.fireCooldown - dt)
    if state.pendingWeapon and (not animated or weaponMachine.CurrentState == "Hidden") then
        equipWeapon(state.pendingWeapon)
        return
    end
    if state.reloading then
        -- 그래프가 있으면 Reload 재생 완료 콜백이 탄창을 채운다.
        -- 그래프가 없는 경우에만 타이머로 완료한다.
        if not animated then
            state.reloadRemaining = math.max(0.0, state.reloadRemaining - dt)
            if state.reloadRemaining == 0.0 then completeReload() end
        end
        return
    end
    if state.pendingWeapon then return end
    if IsKeyPressed("H") then
        state.weaponEquipped = not state.weaponEquipped
        if animated then weaponGraph:SetBool("Equipped", state.weaponEquipped) end
        print(state.weaponEquipped and "[FPS Gun] 무기 꺼내기" or "[FPS Gun] 무기 넣기")
    end
    if IsKeyPressed("R") and canUseWeapon() then startReload() end
    if IsLeftMouseButtonPressed() or (config.automatic and IsLeftMouseButtonDown()) then fire() end
end

local function publishHud()
    SetGameValue("PlayerAmmo", state.ammo or 0)
    SetGameValue("PlayerMagazineSize", config.magazineSize or 0)
    SetGameValue("PlayerReloading", state.reloading and 1 or 0)
    SetGameValue("PlayerWeapon", config.hudId or 1)
end

local function initialize()
    ready = false
    hasCamera, viewTargetAssigned = false, false
    cameraComponent = nil
    weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
    muzzleFlash = nil
    local initialWeapon = weapons[state.weaponId] and state.weaponId or "M4"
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
    state.standingCapsuleHalfHeight = state.standingCapsuleHalfHeight or obj:GetCapsuleHalfHeight()
    state.crouching = obj:GetCapsuleHalfHeight() < state.standingCapsuleHalfHeight - 0.0001
    obj:SetJumpZVelocity(config.jumpSpeed * 100.0)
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
    ready = equipWeapon(initialWeapon)
    print("[FPS] WASD: 이동 / 마우스: 시점 / Shift: 달리기")
    print("[FPS] 좌클릭: 사격 (M4는 누르고 있으면 연사) / R: 재장전 / H: 무기 넣기·꺼내기")
    print("[FPS] 1: M4 (30발) / 2: Mark23 (12발)")
    print("[FPS] Ctrl 유지: 웅크리기 / Space: 점프 (놓으면 상승 단축)")
    print("[FPS] 우클릭 유지: 조준 / 해제: 평상시 시야")
end

function BeginPlay()
    state.pitch = nil
    state.weaponId, state.pendingWeapon, state.weaponAmmo = nil, nil, {}
    state.ammo = nil
    state.reloadRemaining = 0.0
    state.reloading = false
    state.fireCooldown = 0.0
    state.weaponEquipped = true
    state.standingCapsuleHalfHeight, state.crouching = nil, false
    initialize()
end

function OnReload()
    initialize()
end

local function updateMovement()
    local crouchHeight = math.min(config.crouchHalfHeight, state.standingCapsuleHalfHeight)
    if IsKeyDown("ctrl") and not obj:IsFalling() then
        if obj:TrySetCapsuleHalfHeight(crouchHeight) then
            state.crouching = obj:GetCapsuleHalfHeight() < state.standingCapsuleHalfHeight - 0.0001
        end
    elseif not IsKeyDown("ctrl") and state.crouching then
        -- 천장이 막으면 웅크림을 유지하고 다음 프레임에 다시 일어서기를 시도한다.
        if obj:TrySetCapsuleHalfHeight(state.standingCapsuleHalfHeight) then state.crouching = false end
    end
    if IsKeyPressed("space") then
        -- 웅크린 상태에서는 먼저 일어설 공간을 확보한 뒤 점프한다.
        if state.crouching and obj:TrySetCapsuleHalfHeight(state.standingCapsuleHalfHeight) then
            state.crouching = false
        end
        if not state.crouching then obj:Jump() end
    end
    if IsKeyReleased("space") then obj:StopJumping() end
    local speed = state.crouching and config.crouchSpeed
        or (IsKeyDown("shift") and config.sprintSpeed or config.walkSpeed)
    obj:SetMaxWalkSpeed(speed * 100.0)
end

function Tick(dt)
    if not ready or dt <= 0.0 then return end
    updateMovement()
    updateCamera()
    updateAim(dt)
    updateWeapon(dt)
    publishHud()
    -- 플레이 시작 시 컨트롤러 생성이 BeginPlay보다 늦어도 다음 Tick에서 적용된다.
    if hasCamera and not viewTargetAssigned then
        viewTargetAssigned = SetViewTargetWithBlend(obj, 0.0)
    end
end

function EndPlay()
    if hasCamera and cameraComponent and cameraComponent:IsValid() then
        cameraComponent.FieldOfView = aimConfig.normalFOV
    end
    state.aiming, state.aimAlpha = false, 0.0
    if muzzleFlash and muzzleFlash:IsValid() then muzzleFlash:Deactivate() end
    ready, hasCamera = false, false
    weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
    cameraComponent = nil
    muzzleFlash = nil
end
