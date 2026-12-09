-- ACharacter용 FPS 조작 / M4·Mark23·Vector 무기 교체.
-- 씬: CapsuleComponent 직속 CameraComponent와 SkeletalMeshComponent를 사용한다.
-- 같은 손·무기 컴포넌트의 메시와 애니메이션을 교체한다. 전신 메시는 사용하지 않는다.
-- 카메라: bExternalInputManaged=true, bUsePawnControlRotation=false.
-- 캐릭터: bUseControllerRotationPitch/Yaw=true. Tick에서 pitch를 카메라로 옮긴다.
-- 사격: WeaponTrace(Weapon 채널)로 맞은 액터를 찾고, "Enemy" 태그면 Combat.ApplyDamage(GAS)로 피해를 준다.
-- HUD용 게임 값: PlayerAmmo / PlayerMagazineSize / PlayerReloading / PlayerWeapon (1=M4, 2=Mark23, 3=Vector).
local Combat = require("GAS/Combat")
local EnemyCore = require("Enemy/EnemyCore") -- 총소리 경보(AlertInRadius)만 쓴다

local interactionConfig = {
    range = 2.5, -- m. 무기는 플레이어 위치, 회복·탄약은 화면 중앙 레이를 기준으로 한다.
    pickups = { WeaponPickupM4 = "M4", WeaponPickupVector = "Vector" },
    ammoPickupTag = "AmmoPickup",
    medicPickupTag = "MedicPickup",
}

local ammoConfig = { maxReserve = 300 } -- M4/Vector 각각의 예비탄 상한. 탄창 안의 탄약은 별도다.

-- 플레이어 총기 소리. 실제 Draw/Shoot/Reload 애니메이션 진입 시 재생한다.
local weaponSoundConfig = {
    enabled = true, volume = 0.8, pitch = 1.0,
    shootPitchMin = 0.84, shootPitchMax = 1.16, -- 발사마다 기본 pitch에 곱하는 랜덤 범위.
    M4 = { Equip = "Content/Sounds/m4_equip.mp3", Shoot = "Content/Sounds/m4_fire.mp3", Reload = "Content/Sounds/m4_reload.mp3" },
    Mark23 = { Equip = "Content/Sounds/mark23_equip.mp3", Shoot = "Content/Sounds/mark23_fire.mp3", Reload = "Content/Sounds/mark23_reload.mp3" },
    Vector = { Equip = "Content/Sounds/vector_equip.mp3", Shoot = "Content/Sounds/vector_fire.mp3", Reload = "Content/Sounds/vector_reload.mp3" },
}

-- 한 걸음당 이동 거리(m). 기본 속도에서 걷기 약 0.46초, 달리기 약 0.32초 간격.
local footstepConfig = {
    enabled = true,
    sounds = {
        "Content/Sounds/footstep1.mp3",
        "Content/Sounds/footstep2.mp3",
        "Content/Sounds/footstep3.mp3",
    },
    minSpeed = 0.15,
    walkStride = 1.6, sprintStride = 1.9, crouchStride = 1.2,
    walkVolume = 0.65, sprintVolume = 0.8, crouchVolume = 0.4,
}

local dropConfig = {
    forwardDistance = 0.8, sideDistance = 0.65, heightOffset = 0.05, -- 생성 위치(m).
    forwardSpeed = 3.0, upwardSpeed = 0.2, -- 던지는 속도(m/s).
    spin = FVector(3.0, 4.0, 2.0), -- 회전 속도(rad/s).
    M4 = { mesh = "FBX/m4a1/m4_Static.fbx.bin", tag = "WeaponPickupM4", mass = 3.2, yaw = 0.0 },
    Vector = { mesh = "FBX/vetor/vetor_Static.fbx.bin", tag = "WeaponPickupVector", mass = 2.5, yaw = -90.0 },
}

local wallRunConfig = {
    enabled = true,
    debug = true, -- 진입/해제 사유를 로그에 기록한다.
    speed = 8.5, -- m/s. W를 누르면 진입 시 결정한 벽 평행 방향으로 달린다.
    duration = 0.6, -- 초. 착지하기 전까지 한 번만 발동한다.
    cooldown = 1.0, -- 종료 후 재사용 대기 시간(초). 착지해도 초기화하지 않는다.
    contactProbeDistance = 0.08, -- m. 월런 유지 중 캡슐 표면에서 벽 쪽으로 검사하는 거리.
    maxNormalZ = 0.2, -- 수직에 가까운 벽만 허용한다. 바닥/경사면 제외.
    turnBlendSpeed = 16.0, -- 시선 회전 보간 속도. 작을수록 천천히 벽 평행 방향을 바라본다.
    leanAngle = -10.0, -- 도. 월런 중 벽 쪽으로 기울이는 액터 Roll 각도.
    leanBlendSpeed = 10.0, -- 기울기 진입/복귀 보간 속도.
    upwardSpeed = 1.2, -- m/s. 월런 진입 시 위쪽 속도.
    downwardAcceleration = 1.6, -- m/s². 상승 속도를 줄인 뒤 아래로 내려오게 하는 가속도.
    maxRise = 0.6, -- m. 월런 진입 높이보다 이만큼까지만 올라간다. 0이면 진입 높이 유지, 음수면 제한 없음.
    adhesionSpeed = 1.6, -- m/s. 벽에 붙어 있도록 벽 쪽으로 미는 속도.
}

local slideConfig = {
    enabled = true,
    minSprintSpeed = 4.5, -- m/s. Shift로 달리며 이 속도에 도달한 뒤 Ctrl을 누른다.
    sprintInputGrace = 0.3, -- Shift를 놓은 뒤 Ctrl을 연달아 눌러도 인식하는 시간(초).
    startSpeed = 7.5, -- m/s.
    deceleration = 6.0, -- m/s².
    endSpeed = 2.2, -- 감속 후 유지하는 최소 속도(m/s).
    duration = 1.2, -- 초. 시간이 지나면 Ctrl 유지 여부와 관계없이 자동으로 일어선다.
    cooldown = 0.6, -- 종료 후 재사용 대기 시간.
    downTime = 0.12, -- 슬라이딩 자세로 내려가는 시간. 높이는 config.crouchHalfHeight 사용.
}

local config = {
    maxShotsPerTick = 4, -- 긴 프레임 지연 뒤 한꺼번에 처리할 연사 발수 상한.
    -- 총소리: 쏘면 이 반경 안의 적이 플레이어 위치를 알아채고 쫓아온다 (EnemyCore 어그로). 탄착점 주변도 알아챈다
    shotNoiseRadius = 30.0,
    impactNoiseRadius = 8.0,
    shotNoiseInterval = 0.4, -- 연사 중 경보를 보내는 최소 간격 (초)
    -- 스크립트의 거리/속도는 m, m/s. CharacterMovement API에 넘길 때만 cm/s로 변환한다.
    walkSpeed = 3.5,
    sprintSpeed = 6.0,
    crouchSpeed = 1.75, -- m/s. 웅크린 동안 달리기보다 우선한다.
    crouchHalfHeight = 0.6, -- 캡슐 로컬 반높이(m). 실제 충돌 크기도 줄인다.
    crouchDownTime = 0.35, -- 완전히 웅크리는 데 걸리는 시간(초). 클수록 천천히 내려간다.
    crouchUpTime = 0.25, -- 완전히 일어서는 데 걸리는 시간(초).
    jumpSpeed = 4.2, -- m/s. 낮추면 점프 높이가 줄어든다.
    cameraComponentName = "UCameraComponent_0", -- 에디터에서 추가한 카메라 이름.
    maxPitch = 89.0,
    reloadDuration = 1.5,
    fireInterval = 0.1,
    automatic = false, -- true면 누르고 있는 동안 fireInterval마다 연사한다.
    damage = 1, -- 한 발 피해 (GAS: × 플레이어 AttackPower).
    targetTag = "Enemy",
    shotRange = 150.0,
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

-- 무기별 탄피 배출 위치. 본 로컬 cm 단위이며, 월드 위치로 변환한 뒤 독립 파티클로 생성한다.
local casingConfig = {
    enabled = true,
    M4 = {
        asset = "Content/Particles/RifleCasing.particle",
        bone = "Main_j",
        offset = FVector(12.0, 3.0, 4.0),
        actorLifetime = 2.0,
    },
    Mark23 = {
        asset = "Content/Particles/PistolCasing.particle",
        bone = "main_j",
        offset = FVector(8.0, 2.0, 8.0), -- 권총 배출구에 맞춰 앞/오른쪽/위 위치 조절.
        actorLifetime = 2.0,
    },
    Vector = {
        asset = "Content/Particles/PistolCasing.particle",
        bone = "main_j", offset = FVector(8.0, 3.0, 4.0), actorLifetime = 2.0,
    },
}

-- 명중 탄흔. 크기는 월드 단위(m), width/height는 PNG 비율(1536:1024)에 맞춘다.
local bulletDecalConfig = {
    enabled = true,
    texture = "Content/Textures/bulletdecal.png",
    width = 0.3,
    height = 0.2,
    depth = 0.03,
    surfaceOffset = 0.001,
    lifetime = 20.0,
    maxActive = 96,
    opacity = 0.95,
    randomRoll = true,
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
    Vector = {
        autoAlignMuzzle = false, muzzleForward = FVector(1.0, 0.0, 0.0),
        fov = 25.0, offset = FVector(0.0, -0.12, 0.1), rotation = FRotator(0.8, 0.0, 0.1),
    },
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

-- 걷기 흔들림 튜닝. 위치는 m, 회전은 degrees. 카메라와 팔은 같은 보행 위상을 사용한다.
local walkBobConfig = {
    enabled = true,
    cyclesPerSecond = 1.8, -- 걷기/달리기 공통 초당 흔들림 주기.
    blendSpeed = 10.0, -- 움직이기 시작/정지할 때 흔들림 세기의 전환 속도.
    minSpeed = 0.1,
    amplitude = 1.0, -- 걷기/달리기 공통 흔들림 크기 배율.
    crouchMultiplier = 0.5,
    aimMultiplier = 0.2, -- 조준 중에는 흔들림을 줄인다.
    cameraOffset = FVector(0.0, 0.0, 0.0), -- 화면 위치 흔들림 비활성화.
    cameraRotation = FRotator(0.0, 0.0, 0.0), -- 화면 회전 흔들림 비활성화.
    weaponOffset = FVector(0.003, 0.008, 0.008), -- 카메라를 따라가는 것에 더할 팔 흔들림.
    weaponRotation = FRotator(0.2, 0.0, 0.3),
}

-- 달리기 자세: 평상시 팔 위치에 더할 값. X=앞, Y=오른쪽, Z=위(m), 회전은 degrees.
local sprintConfig = {
    blendSpeed = 10.0, -- 0이면 즉시 전환.
    fireReadyThreshold = 0.05, -- 달리기를 멈춘 뒤 무기가 거의 복귀하면 사격/조준 허용.
    Vector = { offset = FVector(-0.25, 0.3, 0.08), rotation = FRotator(15.0, -35.0, 0.0) },
    M4 = {
        offset = FVector(-0.35, 0.4, 0.08),
        rotation = FRotator(15.0, -45.0, 0.0),
    },
    Mark23 = {
        offset = FVector(1.0, 0.0, 0.3),
        rotation = FRotator(-45.0, 0.0, 0.0),
    },
}

-- 반동 튜닝 (degrees). 수직은 위로 누적, 수평은 매 발 좌우 랜덤으로 누적한다.
-- 카메라와 무기가 함께 회전하므로 다음 발의 레이 방향에도 반영된다.
local recoilConfig = {
    movementThreshold = 0.1, -- 수평 속도(m/s)가 이 값보다 크면 걷기 상한 사용. 공중도 걷기 상한 적용.
    Vector = {
        verticalPerShot = 0.4, horizontalPerShot = 0.2,
        limits = {
            standing = { maxVertical = 7.0, maxHorizontal = 3.0 },
            walking = { maxVertical = 10.0, maxHorizontal = 4.5 },
            crouching = { maxVertical = 3.5, maxHorizontal = 1.5 },
        },
        aimMultiplier = 0.65, returnDelay = 0.2, returnSpeed = 8.0,
    },
    M4 = {
        verticalPerShot = 0.6,
        horizontalPerShot = 0.25,
        limits = {
            standing = { maxVertical = 8.0, maxHorizontal = 3.0 },
            walking = { maxVertical = 12.0, maxHorizontal = 4.5 },
            crouching = { maxVertical = 4.0, maxHorizontal = 1.5 }, -- 웅크린 채 이동해도 우선 적용.
        },
        aimMultiplier = 0.65,
        returnDelay = 0.2, returnSpeed = 8.0, -- 마지막 발 이후 복귀. returnSpeed=0이면 자동 복귀 없음.
    },
    Mark23 = {
        verticalPerShot = 1.0,
        horizontalPerShot = 0.35,
        limits = {
            standing = { maxVertical = 6.0, maxHorizontal = 2.5 },
            walking = { maxVertical = 9.0, maxHorizontal = 3.5 },
            crouching = { maxVertical = 3.0, maxHorizontal = 1.25 },
        },
        aimMultiplier = 0.65,
        returnDelay = 0.2, returnSpeed = 8.0,
    },
}

local weapons = {
    Vector = {
        name = "Vector", meshAsset = "FBX/Vector/Vector.fbx.bin", magazineSize = 20,
        weaponForwardOffset = 0.45, weaponVerticalOffset = -1.6, -- Vector 평상시 팔 위치(m).
        animationFolder = "Content/FBX/Vector/", reloadDuration = 1.5, fireInterval = 0.06,
        automatic = true, damage = 1, hudId = 3,
        clips = { Draw = "Vector_Draw", Idle = "Vector_Idle", Shoot = "Vector_Shoot",
            Reload = "Vector_Reload", Hide = "Vector_Hide" },
        muzzleFlashBone = "main_j", muzzleFlashOffset = FVector(44.0, 0.0, 4.0),
    },
    M4 = {
        name = "M4", meshAsset = "FBX/M4/M4.fbx.bin", magazineSize = 30,
        weaponForwardOffset = 0.45, weaponVerticalOffset = -1.6,
        animationFolder = "Content/FBX/M4/", reloadDuration = 1.5, fireInterval = 0.1,
        automatic = true, damage = 1, hudId = 1,
        clips = { Draw = "M4_Draw", Idle = "M4_Idle", Shoot = "M4_Fire",
            Reload = "M4_Reload", Hide = "M4_Holster" },
        muzzleFlashBone = "Main_j",
        muzzleFlashOffset = FVector(60.0, 0.0, 2.0), -- M4 본 로컬 cm. 총열에 맞춰 조절한다.
    },
    Mark23 = {
        name = "Mark23", meshAsset = "FBX/Mark23/Mark23.fbx.bin", magazineSize = 12,
        weaponForwardOffset = 0.45, weaponVerticalOffset = -1.6,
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
local hiddenForDropIntro = false
local weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
local cameraComponent = nil
local muzzleFlash = nil

local function clamp(value, minimum, maximum)
    return math.max(minimum, math.min(value, maximum))
end

local function getReserveAmmo(id)
    if id == "Mark23" then return math.huge end -- 권총은 예비탄 무한, 탄창은 12발 유지.
    return math.floor(clamp(tonumber(state.weaponReserveAmmo and state.weaponReserveAmmo[id]) or 0, 0, ammoConfig.maxReserve))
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

local function cameraBasis(rotation)
    local pitch, yaw, roll = math.rad(rotation.pitch), math.rad(rotation.yaw), math.rad(rotation.roll)
    local forward = FVector(math.cos(pitch) * math.cos(yaw), math.cos(pitch) * math.sin(yaw), -math.sin(pitch))
    local right = FVector(-math.sin(yaw), math.cos(yaw), 0.0)
    local up = FVector(math.sin(pitch) * math.cos(yaw), math.sin(pitch) * math.sin(yaw), math.cos(pitch))
    return forward, right * math.cos(roll) + up * math.sin(roll),
        up * math.cos(roll) - right * math.sin(roll)
end

local function removeCameraBob()
    if not hasCamera or not cameraComponent or not cameraComponent:IsValid() then return end
    if state.cameraBobOffset then cameraComponent.Location = cameraComponent.Location - state.cameraBobOffset end
    if state.cameraBobRotation then
        local rotation, bob = cameraComponent.Rotation, state.cameraBobRotation
        cameraComponent.Rotation = FRotator(rotation.pitch - bob.pitch, rotation.yaw - bob.yaw, rotation.roll - bob.roll)
    end
    state.cameraBobOffset, state.cameraBobRotation = nil, nil
end

local function removeCameraRecoil()
    if hasCamera and cameraComponent and cameraComponent:IsValid() then
        local rotation = cameraComponent.Rotation
        cameraComponent.Rotation = FRotator(rotation.pitch - (state.appliedRecoilPitch or 0.0),
            rotation.yaw - (state.appliedRecoilYaw or 0.0), rotation.roll)
    end
    state.appliedRecoilPitch, state.appliedRecoilYaw = 0.0, 0.0
end

local function resetRecoil()
    removeCameraRecoil()
    state.recoilPitch, state.recoilYaw, state.recoilWait = 0.0, 0.0, 0.0
end

function OnTutorialPickupSkip()
    removeCameraBob()
    resetRecoil()
    state.pitch, state.wallRunLean = 25.0, 0.0
    state.sliding, state.wallRunning, state.crouchJumpRequested = false, false, false
    state.slideSprintGrace = 0.0
end

local function getRecoilLimits(recoil)
    if state.crouching then return recoil.limits.crouching end
    local velocity = obj.Velocity
    local threshold = recoilConfig.movementThreshold
    if obj:IsFalling() or velocity.x * velocity.x + velocity.y * velocity.y > threshold * threshold then
        return recoil.limits.walking
    end
    return recoil.limits.standing
end

local function updateRecoil(dt)
    local recoil = recoilConfig[state.weaponId] or recoilConfig.M4
    local wait = state.recoilWait or 0.0
    state.recoilWait = math.max(0.0, wait - dt)
    local recoveryTime = math.max(0.0, dt - wait)
    if recoveryTime > 0.0 and recoil.returnSpeed > 0.0 then
        local decay = math.exp(-recoil.returnSpeed * recoveryTime)
        state.recoilPitch = (state.recoilPitch or 0.0) * decay
        state.recoilYaw = (state.recoilYaw or 0.0) * decay
        if math.abs(state.recoilPitch) < 0.001 then state.recoilPitch = 0.0 end
        if math.abs(state.recoilYaw) < 0.001 then state.recoilYaw = 0.0 end
    end
    -- 사격하지 않는 중에도 자세가 바뀌면 새 상한을 즉시 적용한다.
    local limits = getRecoilLimits(recoil)
    state.recoilPitch = clamp(state.recoilPitch or 0.0, 0.0, limits.maxVertical)
    state.recoilYaw = clamp(state.recoilYaw or 0.0, -limits.maxHorizontal, limits.maxHorizontal)
end

local function updateWeaponTransform()
    if not hasCamera or not cameraComponent:IsValid()
        or not weaponMesh or not weaponMesh:IsValid() then return end
    local viewRotation = cameraComponent.Rotation
    local forward, right, up = cameraBasis(viewRotation)
    local aim = aimConfig[state.weaponId] or aimConfig.M4
    local alpha = state.aimAlpha or 0.0
    local sprint = sprintConfig[state.weaponId] or sprintConfig.M4
    local sprintAlpha = state.sprintAlpha or 0.0
    local bobOffset = state.weaponBobOffset or FVector(0, 0, 0)
    local bobRotation = state.weaponBobRotation or FRotator(0, 0, 0)
    weaponMesh.Location = cameraComponent.Location
        + forward * (config.weaponForwardOffset + aim.offset.x * alpha + sprint.offset.x * sprintAlpha + bobOffset.x)
        + right * (aim.offset.y * alpha + sprint.offset.y * sprintAlpha + bobOffset.y)
        + up * (config.weaponVerticalOffset + aim.offset.z * alpha + sprint.offset.z * sprintAlpha + bobOffset.z)
    weaponMesh.Rotation = FRotator(viewRotation.pitch + aim.rotation.pitch * alpha + sprint.rotation.pitch * sprintAlpha + bobRotation.pitch,
        viewRotation.yaw + aim.rotation.yaw * alpha + sprint.rotation.yaw * sprintAlpha + bobRotation.yaw,
        viewRotation.roll + aim.rotation.roll * alpha + sprint.rotation.roll * sprintAlpha + bobRotation.roll)
    if aim.autoAlignMuzzle and alpha > 0.0 and not state.sprinting and sprintAlpha <= sprintConfig.fireReadyThreshold then
        obj:AlignMuzzleToCamera(config.weaponComponentName, cameraComponent.Name,
            config.muzzleFlashBone, config.muzzleFlashOffset, aim.muzzleForward,
            alpha, aimConfig.minMuzzleDistance)
    end
end

local function updateCamera()
    if not hasCamera or not cameraComponent:IsValid() then return end
    local rotation = obj.Rotation
    state.pitch = clamp(state.pitch + rotation.pitch, -config.maxPitch, config.maxPitch)
    obj.Rotation = FRotator(0.0, rotation.yaw, rotation.roll)
    -- 보행 흔들림은 별도로 더하고 빼므로 기준 위치/회전에 누적되지 않는다.
    local cameraRotation = cameraComponent.Rotation
    -- 엔진 Pitch는 음수일 때 위를 향한다. 실제 적용한 양만 기억해 다음 프레임에 제거한다.
    local pitch = clamp(state.pitch - (state.recoilPitch or 0.0), -config.maxPitch, config.maxPitch)
    state.appliedRecoilPitch = pitch - state.pitch
    state.appliedRecoilYaw = state.recoilYaw or 0.0
    cameraComponent.Rotation = FRotator(pitch, cameraRotation.yaw + state.appliedRecoilYaw, cameraRotation.roll)
end

local function updateWalkBob(dt)
    if not hasCamera or not cameraComponent:IsValid() then return end
    local velocity = obj.Velocity
    local speed = math.sqrt(velocity.x * velocity.x + velocity.y * velocity.y)
    local moving = walkBobConfig.enabled and not state.sliding
        and speed > walkBobConfig.minSpeed and not obj:IsFalling()
    local target = 0.0
    if moving then
        state.bobPhase = ((state.bobPhase or 0.0)
            + dt * math.pi * 2.0 * walkBobConfig.cyclesPerSecond) % (math.pi * 2.0)
        target = walkBobConfig.amplitude
        if state.crouching then target = target * walkBobConfig.crouchMultiplier end
        target = target * (1.0 + (walkBobConfig.aimMultiplier - 1.0) * (state.aimAlpha or 0.0))
    end
    local blend = walkBobConfig.blendSpeed <= 0.0 and 1.0 or (1.0 - math.exp(-walkBobConfig.blendSpeed * dt))
    state.bobWeight = (state.bobWeight or 0.0) + (target - (state.bobWeight or 0.0)) * blend
    if target == 0.0 and state.bobWeight < 0.0001 then state.bobWeight, state.bobPhase = 0.0, 0.0 end
    local side = math.sin(state.bobPhase or 0.0) * state.bobWeight
    local vertical = math.sin((state.bobPhase or 0.0) * 2.0) * state.bobWeight
    local forward, right, up = cameraBasis(cameraComponent.Rotation)
    local offset, rotation = walkBobConfig.cameraOffset, walkBobConfig.cameraRotation
    state.cameraBobOffset = forward * (offset.x * vertical) + right * (offset.y * side) + up * (offset.z * vertical)
    state.cameraBobRotation = FRotator(rotation.pitch * vertical, rotation.yaw * side, rotation.roll * side)
    cameraComponent.Location = cameraComponent.Location + state.cameraBobOffset
    local base = cameraComponent.Rotation
    cameraComponent.Rotation = FRotator(base.pitch + state.cameraBobRotation.pitch,
        base.yaw + state.cameraBobRotation.yaw, base.roll + state.cameraBobRotation.roll)
    offset, rotation = walkBobConfig.weaponOffset, walkBobConfig.weaponRotation
    state.weaponBobOffset = FVector(offset.x * vertical, offset.y * side, offset.z * vertical)
    state.weaponBobRotation = FRotator(rotation.pitch * vertical, rotation.yaw * side, rotation.roll * side)
    updateWeaponTransform()
end

local function playFootstep(volume)
    local path = footstepConfig.sounds[math.random(#footstepConfig.sounds)]
    local ok, message = pcall(function() PlaySound2D(path, volume, 1.0) end)
    if not ok and not state.footstepSoundWarned then
        state.footstepSoundWarned = true
        print("[FPS Footstep] " .. path .. ": " .. tostring(message))
    end
end

local function updateFootsteps(dt)
    local falling = obj:IsFalling()
    local landed = state.footstepWasFalling == true and not falling
    state.footstepWasFalling = falling
    if landed and footstepConfig.enabled and not state.dead then
        local volume = state.crouching and footstepConfig.crouchVolume
            or (state.sprinting and footstepConfig.sprintVolume or footstepConfig.walkVolume)
        playFootstep(volume)
        -- 착지를 한 걸음으로 세고 다음 걸음부터 다시 누적한다. 같은 프레임 중복 재생 방지.
        state.footstepProgress = 0.0
        return
    end
    local velocity = obj.Velocity
    local speed = math.sqrt(velocity.x * velocity.x + velocity.y * velocity.y)
    if state.wallRunning and state.wallRunDirection then
        -- 벽에 붙이는 속도는 걸음으로 세지 않고 벽을 따라 이동한 속도만 사용한다.
        local direction = state.wallRunDirection
        speed = math.abs(velocity.x * direction.x + velocity.y * direction.y)
    end
    if not footstepConfig.enabled or state.dead or (falling and not state.wallRunning)
        or state.sliding or speed < footstepConfig.minSpeed then
        state.footstepProgress = 0.0
        return
    end
    local stride, volume = footstepConfig.walkStride, footstepConfig.walkVolume
    if state.wallRunning then
        stride, volume = footstepConfig.sprintStride, footstepConfig.sprintVolume
    elseif state.crouching then
        stride, volume = footstepConfig.crouchStride, footstepConfig.crouchVolume
    elseif state.sprinting then
        stride, volume = footstepConfig.sprintStride, footstepConfig.sprintVolume
    end
    -- 실제 수평 속도에 비례해 주기를 진행한다. 달리기 가속/감속에도 자연스럽게 맞춘다.
    local progress = (state.footstepProgress or 0.0) + speed * dt / stride
    state.footstepProgress = progress % 1.0
    if progress < 1.0 then return end
    -- 긴 프레임에서 여러 걸음을 지나도 한 번만 재생해 소리가 겹치는 것을 막는다.
    playFootstep(volume)
end

local function addShotRecoil()
    local recoil = recoilConfig[state.weaponId] or recoilConfig.M4
    local limits = getRecoilLimits(recoil)
    local multiplier = 1.0 + (recoil.aimMultiplier - 1.0) * (state.aimAlpha or 0.0)
    state.recoilPitch = clamp((state.recoilPitch or 0.0) + recoil.verticalPerShot * multiplier,
        0.0, limits.maxVertical)
    local horizontal = (math.random() * 2.0 - 1.0) * recoil.horizontalPerShot * multiplier
    state.recoilYaw = clamp((state.recoilYaw or 0.0) + horizontal, -limits.maxHorizontal, limits.maxHorizontal)
    state.recoilWait = recoil.returnDelay
    -- 이번 발의 판정 이후 즉시 화면/무기에 반영. 다음 발은 반동이 적용된 방향으로 발사한다.
    removeCameraBob()
    removeCameraRecoil()
    updateCamera()
    updateWalkBob(0.0)
end

local function completeReload()
    if state.dead then return end
    local loaded = math.min(math.max(0, config.magazineSize - state.ammo), getReserveAmmo(state.weaponId))
    state.ammo = state.ammo + loaded
    if state.weaponId ~= "Mark23" then
        state.weaponReserveAmmo[state.weaponId] = getReserveAmmo(state.weaponId) - loaded
    end
    state.reloadRemaining = 0.0
    state.reloading = false
    logAmmo("RELOAD 완료")
end

local function playWeaponSound(action)
    if not weaponSoundConfig.enabled then return end
    local sounds = weaponSoundConfig[state.weaponId]
    local path = sounds and sounds[action]
    if not path then return end
    local pitch = weaponSoundConfig.pitch
    if action == "Shoot" then
        local low = math.max(0.01, math.min(weaponSoundConfig.shootPitchMin, weaponSoundConfig.shootPitchMax))
        local high = math.max(low, weaponSoundConfig.shootPitchMin, weaponSoundConfig.shootPitchMax)
        pitch = pitch * (low + (high - low) * math.random())
    end
    -- 사운드 오류 때문에 애니메이션/게임플레이 콜백이 중단되지 않도록 한다.
    local ok, message = pcall(function()
        PlaySound2D(path, weaponSoundConfig.volume, pitch)
    end)
    if not ok then
        state.weaponSoundWarnings = state.weaponSoundWarnings or {}
        if not state.weaponSoundWarnings[path] then
            state.weaponSoundWarnings[path] = true
            print("[FPS Sound] " .. path .. ": " .. tostring(message))
        end
    end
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
        local function consumeShot(anim)
            anim:SetBool("ShotRequested", false)
            playWeaponSound("Shoot")
        end
        local draw = machine:AddState("Draw", drawPose, {
            OnEnter = function() playWeaponSound("Equip") end,
        })
        local idle = machine:AddState("Idle", idlePose)
        local shootA = machine:AddState("ShootA", shotA, { OnEnter = consumeShot })
        local shootB = machine:AddState("ShootB", shotB, { OnEnter = consumeShot })
        local reload = machine:AddState("Reload", reloadPose, {
            OnEnter = function(anim)
                anim:SetBool("ReloadRequested", false)
                anim:SetBool("ShotRequested", false)
                state.reloadRemaining = config.reloadDuration
                playWeaponSound("Reload")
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

local function ejectCasing()
    local casing = casingConfig[state.weaponId]
    if not casing or not casingConfig.enabled or state.casingSpawnFailed[state.weaponId] then return end
    if not weaponMesh or not weaponMesh:IsValid() then return end
    local ok, message = pcall(function()
        local origin = obj:GetSocketWorldPosition(config.weaponComponentName, casing.bone, casing.offset)
        local rotation = weaponMesh.Rotation
        local worldRotation = FRotator(rotation.pitch, obj.Rotation.yaw + rotation.yaw, rotation.roll)
        -- 발마다 별도 시스템을 생성해 앞서 배출된 탄피를 초기화하거나 무기에 붙여 끌고 가지 않는다.
        local actor = SpawnParticle(casing.asset, origin, worldRotation, { lifetime = casing.actorLifetime })
        assert(actor and actor:IsValid(), "탄피 파티클 생성 실패")
    end)
    if not ok then
        state.casingSpawnFailed[state.weaponId] = true
        print("[FPS Casing] 생성 실패 (스크립트 리로드 시 재시도): " .. tostring(message))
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
        -- 템플릿 재설정으로 새 이미터가 생긴 뒤 방출을 끈다. 실제 사격에서만 Activate(true).
        muzzleFlash:Deactivate()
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
    resetRecoil()
    state.ammo = math.floor(clamp(tonumber(state.weaponAmmo[id]) or config.magazineSize,
        0, config.magazineSize))
    state.reloading, state.reloadRemaining, state.fireCooldown = false, 0.0, 0.0
    state.weaponEquipped = true
    state.aiming, state.aimAlpha = false, 0.0
    if hasCamera and cameraComponent:IsValid() then cameraComponent.FieldOfView = aimConfig.normalFOV end
    weaponMesh = mesh
    setupWeaponAnimation()
    if not graphAvailable() then playWeaponSound("Equip") end
    setupMuzzleFlash()
    logAmmo("장착")
    return true
end

local function requestWeapon(id)
    if state.reloading then return end -- 장전 중 전환 입력은 예약하지 않고 무시한다.
    if not weapons[id] or not state.ownedWeapons or not state.ownedWeapons[id] then return end
    if state.weaponId == id then
        local wasEquipped = state.weaponEquipped
        state.pendingWeapon = nil
        state.weaponEquipped = true
        if graphAvailable() then weaponGraph:SetBool("Equipped", true)
        elseif not wasEquipped then playWeaponSound("Equip") end
        return
    end
    state.pendingWeapon = id
    state.weaponEquipped = false
    -- 기존 무기의 Hide/Holster가 끝나면 새 메시로 바꾸고 Draw를 재생한다.
    if graphAvailable() then weaponGraph:SetBool("Equipped", false) end
end

local function canUseWeapon()
    if state.dead or GetGameValue("PlayerDead", 0) >= 1 then return false end
    if not hasCamera or not state.weaponEquipped or state.reloading or state.pendingWeapon then return false end
    if not graphAvailable() then return true end
    local current = weaponMachine.CurrentState
    return current == "Idle" or current == "ShootA" or current == "ShootB"
end

local function dropPrimaryWeapon(id, origin, direction)
    local drop = dropConfig[id]
    if not drop or type(SpawnPhysicsPickup) ~= "function" then
        print("[FPS Pickup] 무기 교체 드롭에는 SpawnPhysicsPickup API가 포함된 실행 파일이 필요합니다.")
        return false
    end
    local forward = FVector(direction.x, direction.y, 0.0):Normalize()
    if forward:Length() < 0.001 then
        local yaw = math.rad(obj.Rotation.yaw)
        forward = FVector(math.cos(yaw), math.sin(yaw), 0.0)
    end
    local right = FVector(-forward.y, forward.x, 0.0)
    local velocity = forward * dropConfig.forwardSpeed + FVector(0.0, 0.0, dropConfig.upwardSpeed)
    local rotation = FRotator(0.0, obj.Rotation.yaw + drop.yaw, 0.0)
    -- 벽이나 다른 픽업과 겹치지 않는 위치를 찾는다. 전부 막혔으면 교체를 취소한다.
    for _, side in ipairs({ 1.0, -1.0, 0.0 }) do
        local location = origin + forward * dropConfig.forwardDistance
            + right * (dropConfig.sideDistance * side) + FVector(0.0, 0.0, dropConfig.heightOffset)
        local ok, actor = pcall(function()
            return SpawnPhysicsPickup(drop.mesh, location, rotation, velocity, drop.tag,
                { mass = drop.mass, scale = 0.01, spin = dropConfig.spin })
        end)
        if not ok then print("[FPS Pickup] 무기 드롭 실패: " .. tostring(actor)); return false end
        if actor and actor:IsValid() then return true end
    end
    print("[FPS Pickup] 총을 떨어뜨릴 공간이 없습니다. 무기를 유지합니다.")
    return false
end

local function findNearbyWeapon(origin)
    local playerPosition = obj.Location
    local nearest, nearestId, nearestDistance
    for tag, weaponId in pairs(interactionConfig.pickups) do
        if not state.ownedWeapons[weaponId] then
            for _, pickup in ipairs(FindActorsInRadius(playerPosition, interactionConfig.range, tag)) do
                if pickup:IsValid() then
                    local distance = (pickup.Location - playerPosition):Length()
                    if nearestDistance and distance >= nearestDistance then break end
                    local reach = pickup.Location - origin
                    local length = reach:Length()
                    local obstacle = length > 0.001 and WeaponTrace(origin, reach:Normalize(), length)
                    if not obstacle or obstacle.Actor == pickup then
                        nearest, nearestId, nearestDistance = pickup, weaponId, distance
                        break
                    end
                end
            end
        end
    end
    return nearest, nearestId
end

local function updateInteraction()
    SetGameValue("PlayerCanInteract", 0)
    if not hasCamera or GetGameValue("PlayerDead", 0) >= 1 then return end
    local width, height = GetViewportSize()
    if width <= 0 or height <= 0 then return end
    local origin, direction = ScreenToWorldRay(width * 0.5, height * 0.5)
    if not origin or not direction then return end
    local hit = WeaponTrace(origin, direction, interactionConfig.range)
    local aimed = hit and hit.Actor
    if aimed and aimed:IsValid() and aimed:HasTag(interactionConfig.medicPickupTag) then
        SetGameValue("PlayerCanInteract", 1)
        if IsKeyPressed("E") then
            -- HUD 값만 바꾸지 않고 기존 GAS 회복 경로를 사용한다. MaxHealth 상한은 GAS가 적용한다.
            local amount = math.max(1, GetGameValue("PlayerMaxHealth", 10))
            if Combat.Heal(obj, amount, obj) then
                SetGameValue("PlayerCanInteract", 0)
                aimed:Destroy()
                print("[FPS Medic] 체력 최대 회복")
            end
        end
        return
    end
    if aimed and aimed:IsValid() and aimed:HasTag(interactionConfig.ammoPickupTag) then
        SetGameValue("PlayerCanInteract", 1)
        if IsKeyPressed("E") then
            state.weaponReserveAmmo.M4, state.weaponReserveAmmo.Vector = ammoConfig.maxReserve, ammoConfig.maxReserve
            SetGameValue("PlayerCanInteract", 0)
            aimed:Destroy()
            print("[FPS Ammo] M4/Vector 예비탄 각각 " .. ammoConfig.maxReserve .. "발 보충")
        end
        return
    end
    if state.reloading or state.pendingWeapon then return end
    local pickup, weaponId = findNearbyWeapon(origin)
    if not pickup then return end
    SetGameValue("PlayerCanInteract", 1)
    if IsKeyPressed("E") then
        local previous = state.primaryWeapon
        if previous and previous ~= weaponId then
            if not dropPrimaryWeapon(previous, origin, direction) then return end
            if state.weaponId == previous then state.weaponAmmo[previous] = state.ammo end
            state.ownedWeapons[previous] = false
        end
        state.primaryWeapon = weaponId
        state.ownedWeapons[weaponId] = true
        SetGameValue("PlayerCanInteract", 0)
        pickup:Destroy()
        requestWeapon(weaponId)
        print("[FPS Pickup] 1번 무기: " .. weapons[weaponId].name)
    end
end

local function updateAim(dt)
    state.aiming = canUseWeapon() and not state.sprinting and not state.sliding
        and (state.sprintAlpha or 0.0) <= sprintConfig.fireReadyThreshold and IsRightMouseButtonDown()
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
    if getReserveAmmo(state.weaponId) <= 0 then return end -- 예비탄이 없어도 탄창에 남은 탄약은 발사할 수 있다.
    state.reloading = true
    state.reloadRemaining = config.reloadDuration
    if graphAvailable() then
        weaponGraph:SetBool("ReloadRequested", true)
    else
        playWeaponSound("Reload")
    end
    logAmmo("RELOAD 시작")
end

local function clearBulletDecals()
    for _, decal in ipairs(state.bulletDecals or {}) do
        if decal and decal:IsValid() then decal:Destroy() end
    end
    state.bulletDecals = {}
end

local function spawnBulletDecal(hit)
    if not bulletDecalConfig.enabled or not hit or not hit.Position or not hit.Normal then return end
    if hit.Normal:Length() < 0.0001 then return end
    local decal
    local ok, message = pcall(function()
        local normal = hit.Normal:Normalize()
        local rotation = FRotator()
        rotation:LookDirection(-normal) -- 데칼의 X축이 표면 안쪽을 향하도록 투영한다.
        if bulletDecalConfig.randomRoll then rotation.roll = math.random() * 360.0 end
        decal = SpawnActor("DecalActor", hit.Position + normal * bulletDecalConfig.surfaceOffset,
            rotation, { lifetime = bulletDecalConfig.lifetime })
        assert(decal and decal:IsValid(), "탄흔 액터 생성 실패")
        decal:SetDecalTexture(bulletDecalConfig.texture, 1.0, 1.0, 1.0, bulletDecalConfig.opacity)
        -- 데칼은 부모 없는 루트 컴포넌트다. 구 실행 파일의 빈 SetWorldScale3D 대신 상대 스케일 API를 사용한다.
        assert(decal:SetComponentRelativeScale("UDecalComponent",
            FVector(bulletDecalConfig.depth, bulletDecalConfig.width, bulletDecalConfig.height)),
            "탄흔 스케일 적용 실패")
        decal:SetDecalFade(0.0, 0.0, bulletDecalConfig.lifetime, 0.0)
    end)
    if not ok then
        if decal and decal:IsValid() then decal:Destroy() end
        if not state.bulletDecalWarned then
            state.bulletDecalWarned = true
            print("[FPS Decal] 탄흔 생성 실패: " .. tostring(message))
        end
        return
    end
    local live = {}
    for _, old in ipairs(state.bulletDecals or {}) do
        if old and old:IsValid() then live[#live + 1] = old end
    end
    live[#live + 1] = decal
    while #live > math.max(1, math.floor(bulletDecalConfig.maxActive)) do
        local oldest = table.remove(live, 1)
        if oldest:IsValid() then oldest:Destroy() end
    end
    state.bulletDecals = live
end

local function canFireWhileMoving()
    -- 슬라이딩은 달리기 자세가 복귀하는 중에도 즉시 사격할 수 있다.
    return not state.sprinting and (state.sliding
        or (state.sprintAlpha or 0.0) <= sprintConfig.fireReadyThreshold)
end

local function fire(quick, fireInterval)
    -- 단발/연사 모두 탄약 차감·레이·피해·머즐 플래시보다 먼저 차단한다.
    if not canFireWhileMoving() then return end
    if not canUseWeapon() or state.fireCooldown > 0.0 then return end
    if state.ammo <= 0 then startReload(); return end

    local width, height = GetViewportSize()
    local viewOrigin, viewDirection = ScreenToWorldRay(width * 0.5, height * 0.5)
    if not viewOrigin or not viewDirection then return end
    -- 머즐 플래시와 같은 본/오프셋을 사용해 애니메이션과 스케일까지 적용된 총구에서 발사한다.
    local origin = obj:GetSocketWorldPosition(config.weaponComponentName,
        config.muzzleFlashBone, config.muzzleFlashOffset)
    -- WeaponTrace는 자기 액터를 제외하고 사거리 안에서 처음 막힌 것({ Position, Normal, Distance, Actor })을 반환한다.
    local aimHit = WeaponTrace(viewOrigin, viewDirection, config.shotRange)
    local aimPoint = aimHit and aimHit.Position or viewOrigin + viewDirection * config.shotRange
    local direction = (aimPoint - origin):Normalize()
    -- 총구가 엄폐물에 가려 있으면 조준점까지 가는 도중 먼저 맞는다.
    local hit = WeaponTrace(origin, direction, config.shotRange)
    local inRange = hit ~= nil
    if hit then spawnBulletDecal(hit) end
    local target = hit and hit.Actor
    local damaged = false
    if target and target:IsValid() and target:HasTag(config.targetTag) and Combat.IsAlive(target) then
        -- 맞은 위치를 넘기면 적이 그 자리에 자기 피격 파티클(hitParticle)을 띄운다
        damaged = Combat.ApplyDamage(obj, target, config.damage, direction, hit.Position, quick) and true or false
        if damaged then
            SetGameValue("PlayerHitSequence", GetGameValue("PlayerHitSequence", 0) + 1)
        end
    end
    local now = GetTime()
    if now >= (state.nextNoiseTime or 0.0) then
        state.nextNoiseTime = now + config.shotNoiseInterval
        EnemyCore.AlertInRadius(obj.Location, config.shotNoiseRadius, obj, 0)
        if inRange then EnemyCore.AlertInRadius(hit.Position, config.impactNoiseRadius, obj, 0) end
    end
    -- 퀵모드: 탄약을 깎지 않는다 (재장전 없음)
    if not quick then state.ammo = state.ammo - 1 end
    state.fireCooldown = state.fireCooldown + fireInterval
    ejectCasing()
    addShotRecoil()
    if graphAvailable() then
        weaponGraph:SetBool("ShotRequested", true)
    else
        playWeaponSound("Shoot")
    end
    if muzzleFlash and muzzleFlash:IsValid() then muzzleFlash:Activate(true) end
    print(string.format("[FPS Gun] %s FIRE %s | %d/%d%s",
        config.name, damaged and "DAMAGE" or (inRange and "HIT" or "MISS"), state.ammo, config.magazineSize,
        damaged and (" -> " .. target.Name) or ""))
    if state.ammo == 0 then startReload() end
    return true
end

local function updateWeapon(dt)
    if state.dead then return end
    if IsKeyPressed("1") and state.primaryWeapon then requestWeapon(state.primaryWeapon) end
    if IsKeyPressed("2") then requestWeapon("Mark23") end
    local animated = graphAvailable()
    local quick = GetGameValue("DropZoneQuickMode", 0) >= 1
    local automatic = quick or config.automatic
    local fireInterval = quick and config.fireInterval * 0.5 or config.fireInterval
    local held = automatic and IsLeftMouseButtonDown()
    local firing = held and canUseWeapon() and canFireWhileMoving()
    -- 계속 연사 중일 때만 초과 시간을 보존한다. 대기/장전/새 클릭은 발사를 적립하지 않는다.
    if firing and state.triggerHeld then
        state.fireCooldown = state.fireCooldown - dt
    else
        state.fireCooldown = math.max(0.0, state.fireCooldown - dt)
    end
    state.triggerHeld = firing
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
        if animated then weaponGraph:SetBool("Equipped", state.weaponEquipped)
        elseif state.weaponEquipped then playWeaponSound("Equip") end
        print(state.weaponEquipped and "[FPS Gun] 무기 꺼내기" or "[FPS Gun] 무기 넣기")
    end
    -- 퀵모드: 탄창을 늘 가득 채우고 R 재장전도 막는다
    if quick then state.ammo = config.magazineSize end
    if IsKeyPressed("R") and canUseWeapon() and not quick then startReload() end
    if IsLeftMouseButtonPressed() or held then
        local shots = 0
        repeat
            if not fire(quick, fireInterval) then break end
            shots = shots + 1
        until not automatic or state.fireCooldown > 0.0 or shots >= config.maxShotsPerTick
        -- 상한을 넘은 밀린 발사는 버린다. 다음 프레임에도 연속 폭발하지 않게 한다.
        if shots >= config.maxShotsPerTick and state.fireCooldown <= 0.0 then
            state.fireCooldown = fireInterval
        end
    end
end

local function publishHud()
    SetGameValue("PlayerAmmo", state.ammo or 0)
    SetGameValue("PlayerReserveAmmo", state.weaponId == "Mark23" and -1 or getReserveAmmo(state.weaponId))
    SetGameValue("PlayerM4ReserveAmmo", getReserveAmmo("M4"))
    SetGameValue("PlayerVectorReserveAmmo", getReserveAmmo("Vector"))
    SetGameValue("PlayerMagazineSize", config.magazineSize or 0)
    SetGameValue("PlayerReloading", state.reloading and 1 or 0)
    SetGameValue("PlayerWeapon", config.hudId or 1)
    local limits = getRecoilLimits(recoilConfig[state.weaponId] or recoilConfig.M4)
    SetGameValue("PlayerRecoilMaxVertical", limits.maxVertical)
    SetGameValue("PlayerRecoilMaxHorizontal", limits.maxHorizontal)
    SetGameValue("PlayerCameraFOV", hasCamera and cameraComponent:IsValid() and cameraComponent.FieldOfView or aimConfig.normalFOV)
    SetGameValue("PlayerAiming", (state.aiming or (state.aimAlpha or 0.0) > 0.01) and 1 or 0)
    SetGameValue("PlayerWeaponEquipped", state.weaponEquipped and not state.pendingWeapon and 1 or 0)
    SetGameValue("PlayerHasM4", state.ownedWeapons and state.ownedWeapons.M4 and 1 or 0)
    SetGameValue("PlayerHasVector", state.ownedWeapons and state.ownedWeapons.Vector and 1 or 0)
end

local function initialize()
    ready = false
    state.footstepProgress, state.footstepSoundWarned = 0.0, false
    state.footstepWasFalling = nil
    state.dead = GetGameValue("PlayerDead", 0) >= 1
    state.deathCleaned = false
    state.triggerHeld = false
    if obj.SetGameplayInputEnabled then obj:SetGameplayInputEnabled(not state.dead) end
    clearBulletDecals()
    state.bulletDecalWarned = false
    hasCamera, viewTargetAssigned = false, false
    cameraComponent = nil
    weaponMesh, weaponGraph, weaponMachine = nil, nil, nil
    muzzleFlash = nil
    state.ownedWeapons = state.ownedWeapons or { M4 = false, Mark23 = true, Vector = false }
    state.weaponReserveAmmo = state.weaponReserveAmmo or {}
    for _, id in ipairs({ "M4", "Vector" }) do
        state.weaponReserveAmmo[id] = math.floor(clamp(tonumber(state.weaponReserveAmmo[id]) or ammoConfig.maxReserve, 0, ammoConfig.maxReserve))
    end
    state.ownedWeapons.Mark23 = true
    -- 이전 스크립트의 독립 M4/Vector 슬롯도 하나의 1번 슬롯으로 정리한다.
    if state.primaryWeapon ~= "M4" and state.primaryWeapon ~= "Vector" then
        if (state.weaponId == "M4" or state.weaponId == "Vector") and state.ownedWeapons[state.weaponId] then
            state.primaryWeapon = state.weaponId
        else
            state.primaryWeapon = state.ownedWeapons.Vector and "Vector" or (state.ownedWeapons.M4 and "M4" or nil)
        end
    end
    state.ownedWeapons.M4 = state.primaryWeapon == "M4"
    state.ownedWeapons.Vector = state.primaryWeapon == "Vector"
    local initialWeapon = weapons[state.weaponId] and state.ownedWeapons[state.weaponId] and state.weaponId or "Mark23"
    SetGameValue("PlayerCanInteract", 0)
    state.casingSpawnFailed = {}
    state.weaponSoundWarnings = {}
    state.sliding, state.slideRemaining, state.slideCooldown = false, 0.0, 0.0
    state.slideCrouchBlocked, state.slideDirection = false, nil
    state.slideSprintGrace, state.slideSprintSpeed = 0.0, 0.0
    state.wallRunning, state.wallRunUsed = false, false
    state.wallRunCooldown = 0.0
    state.wallRunRemaining, state.wallRunWarned = 0.0, false
    state.wallRunDirection, state.wallRunNormal = nil, nil
    state.wallRunLean = 0.0
    state.sprinting, state.sprintAlpha = false, 0.0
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
    state.crouchJumpRequested = false
    obj:SetJumpZVelocity(config.jumpSpeed * 100.0)
    if obj.SetCapsuleAirCollisionEnabled then
        obj:SetCapsuleAirCollisionEnabled(wallRunConfig.enabled)
    end
    cameraComponent = GetComponentByName(config.cameraComponentName)
        or GetComponentByName("CameraComponent")
    hasCamera = obj:HasComponent("UCameraComponent")
        and cameraComponent ~= nil and cameraComponent:IsValid()
    removeCameraBob() -- Lua 재로드 전 프레임의 흔들림을 기준값을 읽기 전에 제거한다.
    resetRecoil()
    state.weaponBobOffset, state.weaponBobRotation = nil, nil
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
    print("[FPS] 달리는 중 Ctrl: 슬라이딩 / 일정 시간 후 자동으로 일어서기")
    print("[FPS] 공중에서 벽 접촉: 월런 / W: 벽 평행 방향으로 달리기")
    print("[FPS] 좌클릭: 사격 (M4는 누르고 있으면 연사) / R: 재장전 / H: 무기 넣기·꺼내기")
    print("[FPS] 1: 주무기 (M4/Vector) / 2: Mark23 / E: 무기 줍기·1번 무기 교체 (기존 총은 물리 드롭)")
    print("[FPS] Ctrl 유지: 웅크리기 / Space: 점프 (놓으면 상승 단축)")
    print("[FPS] 우클릭 유지: 조준 / 해제: 평상시 시야")
end

function IsFPSPlayer()
    return true
end

function BeginPlay()
    SetGameValue("PlayerHitSequence", 0)
    state.weaponReserveAmmo = { M4 = ammoConfig.maxReserve, Vector = ammoConfig.maxReserve }
    state.primaryWeapon = nil
    state.ownedWeapons = { M4 = false, Mark23 = true, Vector = false }
    state.pitch = nil
    state.weaponId, state.pendingWeapon, state.weaponAmmo = nil, nil, {}
    state.ammo = nil
    state.reloadRemaining = 0.0
    state.reloading = false
    state.fireCooldown = 0.0
    state.weaponEquipped = true
    state.standingCapsuleHalfHeight, state.crouching = nil, false
    state.bobPhase, state.bobWeight = 0.0, 0.0
    state.weaponBobOffset, state.weaponBobRotation = nil, nil
    initialize()
end

function OnReload()
    initialize()
end

local function updateMovement(dt)
    local crouchHeight = math.min(config.crouchHalfHeight, state.standingCapsuleHalfHeight)
    local falling = obj:IsFalling()
    local velocity = obj.Velocity
    local horizontalSpeed = math.sqrt(velocity.x * velocity.x + velocity.y * velocity.y)
    state.slideCooldown = math.max(0.0, (state.slideCooldown or 0.0) - dt)
    state.slideSprintGrace = math.max(0.0, (state.slideSprintGrace or 0.0) - dt)
    if not state.sliding and not IsKeyDown("ctrl") then state.slideCrouchBlocked = false end
    -- 슬라이딩 중 Space 입력은 점프를 예약하거나 슬라이딩을 종료하지 않는다.
    local jumpPressed = IsKeyPressed("space") and not state.sliding
    if state.sliding then
        state.slideRemaining = state.slideRemaining - dt
        local multiplier = GetGameValue("DropZoneQuickMode", 0) >= 1 and 4.0 or 1.0
        state.slideSpeed = math.max(slideConfig.endSpeed * multiplier, state.slideSpeed - slideConfig.deceleration * multiplier * dt)
        if falling or state.slideRemaining <= 0.0 or horizontalSpeed < 0.2 then
            state.sliding = false
            state.slideCooldown = slideConfig.cooldown
        end
    elseif slideConfig.enabled and IsKeyPressed("ctrl") and state.slideCooldown <= 0.0
        and state.slideSprintGrace > 0.0 and not falling and not state.crouching
        and not jumpPressed and horizontalSpeed > 0.2 then
        state.sliding = true
        state.slideRemaining = slideConfig.duration
        local multiplier = GetGameValue("DropZoneQuickMode", 0) >= 1 and 4.0 or 1.0
        state.slideSpeed = math.max(slideConfig.startSpeed * multiplier, state.slideSprintSpeed)
        state.slideDirection = FVector(velocity.x, velocity.y, 0.0):Normalize()
        state.slideCrouchBlocked = true
        state.crouchJumpRequested = false
    end
    if jumpPressed and not falling then state.crouchJumpRequested = true end
    if IsKeyReleased("space") or falling then state.crouchJumpRequested = false end
    local currentHeight = obj:GetCapsuleHalfHeight()
    local targetHeight = state.standingCapsuleHalfHeight
    if state.sliding then
        targetHeight = crouchHeight
    elseif IsKeyDown("ctrl") and not state.slideCrouchBlocked and not state.crouchJumpRequested then
        targetHeight = falling and currentHeight or crouchHeight
    end
    -- 캡슐과 카메라/팔을 조금씩 내린다. 발 위치는 API가 유지하며, 일어설 때마다 천장을 검사한다.
    if math.abs(targetHeight - currentHeight) > 0.00001 then
        local duration = targetHeight < currentHeight and config.crouchDownTime or config.crouchUpTime
        if state.sliding then duration = slideConfig.downTime end
        local nextHeight = targetHeight
        if duration > 0.0 then
            local step = (state.standingCapsuleHalfHeight - crouchHeight) * math.max(0.0, dt) / duration
            if targetHeight < currentHeight then nextHeight = math.max(targetHeight, currentHeight - step)
            else nextHeight = math.min(targetHeight, currentHeight + step) end
        end
        obj:TrySetCapsuleHalfHeight(nextHeight)
    end
    state.crouching = obj:GetCapsuleHalfHeight() < state.standingCapsuleHalfHeight - 0.0001
    -- 웅크린 상태에서 점프해도 순간적으로 높이를 바꾸지 않고, 일어선 뒤 점프한다.
    if state.crouchJumpRequested and not state.crouching then
        state.crouchJumpRequested = false
        obj:Jump()
    end
    if IsKeyReleased("space") then obj:StopJumping() end
    local moving = IsKeyDown("W") or IsKeyDown("A") or IsKeyDown("S") or IsKeyDown("D")
        or (velocity.x * velocity.x + velocity.y * velocity.y > 0.01)
    state.sprinting = not state.sliding and IsKeyDown("shift") and moving
        and not state.crouching and not obj:IsFalling()
    if state.sprinting and horizontalSpeed >= slideConfig.minSprintSpeed then
        state.slideSprintGrace = slideConfig.sprintInputGrace
        state.slideSprintSpeed = horizontalSpeed
    end
    if state.sliding or state.crouching or obj:IsFalling() then state.slideSprintGrace = 0.0 end
    local target = state.sprinting and 1.0 or 0.0
    local blend = sprintConfig.blendSpeed <= 0.0 and 1.0 or (1.0 - math.exp(-sprintConfig.blendSpeed * dt))
    state.sprintAlpha = (state.sprintAlpha or 0.0) + (target - (state.sprintAlpha or 0.0)) * blend
    if math.abs(target - state.sprintAlpha) < 0.001 then state.sprintAlpha = target end
    local speed = state.crouching and config.crouchSpeed
        or (IsKeyDown("shift") and config.sprintSpeed or config.walkSpeed)
    if GetGameValue("DropZoneQuickMode", 0) >= 1 then
        speed = speed * 4.0
    elseif GetGameValue("DropZoneDevMode", 0) >= 1 then
        speed = speed * math.max(1, math.min(5, GetGameValue("DropZoneDevSpeed", 3)))
    end
    obj:SetMaxWalkSpeed(speed * 100.0)
    if state.sliding then
        -- 보행 가속/마찰 대신 속도를 한 프레임 적용한다. 엔진의 벽 충돌과 바닥 판정은 유지한다.
        obj:OverrideGroundVelocity(state.slideDirection * state.slideSpeed)
    end
end

local function endWallRun()
    if state.wallRunning then
        state.wallRunCooldown = math.max(state.wallRunCooldown or 0.0, wallRunConfig.cooldown)
    end
    state.wallRunning = false
    state.wallRunRemaining = 0.0
end

local function updateWallRun(dt)
    state.wallRunCooldown = math.max(0.0, (state.wallRunCooldown or 0.0) - dt)
    local falling = obj:IsFalling()
    if not falling then
        endWallRun()
        state.wallRunUsed = false
        return
    end
    if not wallRunConfig.enabled then
        endWallRun()
        return
    end
    if not state.wallRunning and (state.wallRunUsed or state.wallRunCooldown > 0.0) then return end
    -- 이전 실행 파일에서도 새 바인딩 부재로 다른 플레이어 Tick이 중단되지 않도록 한다.
    if not obj.OverrideAirVelocity or not obj.GetAirWallContact or not obj.ProbeCapsuleWall
        or not obj.FaceHorizontalDirection or not obj.SetCapsuleAirCollisionEnabled then
        if not state.wallRunWarned then
            print("[FPS] 월런은 SetCapsuleAirCollisionEnabled를 포함한 최신 캡슐 충돌 API가 필요합니다. 실행 파일을 다시 빌드하세요.")
            state.wallRunWarned = true
        end
        endWallRun()
        return
    end
    -- 공중에서 실제 캡슐이 벽에 닿으면 진입한다. 속도/시선 각도로 제한하지 않는다.
    -- 유지 검사는 같은 캡슐 크기로 벽 쪽을 짧게 스윕한다. 근처 벽 레이는 사용하지 않는다.
    local wall, contact
    if state.wallRunning then
        wall = obj:ProbeCapsuleWall(-state.wallRunNormal, wallRunConfig.contactProbeDistance)
    else
        contact = obj:GetAirWallContact()
        wall = contact and contact.Normal
    end
    if wall and math.abs(wall.z) > wallRunConfig.maxNormalZ then wall = nil end
    if not wall then
        if state.wallRunning and wallRunConfig.debug then print("[FPS WallRun] 종료: 캡슐 벽 접촉 유지 실패") end
        endWallRun()
        return
    end
    if not state.wallRunning then
        local velocity = FVector(contact.Velocity.x, contact.Velocity.y, 0.0)
        local normal = FVector(wall.x, wall.y, 0.0):Normalize()
        local parallel = velocity - normal * velocity:Dot(normal)
        -- 저속/정면 충돌도 허용한다. 이동 성분이 없으면 시선, 마지막으로 벽의 접선으로 방향을 정한다.
        if parallel:Length() < 0.001 then
            local forward = FVector(contact.Forward.x, contact.Forward.y, 0.0)
            parallel = forward - normal * forward:Dot(normal)
            if parallel:Length() < 0.001 then
                parallel = FVector(-normal.y, normal.x, 0.0)
                local right = FVector(-forward.y, forward.x, 0.0)
                if parallel:Dot(right) < 0.0 then parallel = -parallel end
            end
        end
        state.wallRunDirection = parallel:Normalize()
        state.wallRunning, state.wallRunUsed = true, true
        state.wallRunRemaining = wallRunConfig.duration
        state.wallRunElapsed = 0.0
        state.wallRunStartZ = obj.Location.z
        if wallRunConfig.debug then print("[FPS WallRun] 진입: 공중 캡슐 벽 충돌") end
    end
    state.wallRunRemaining = state.wallRunRemaining - dt
    if state.wallRunRemaining <= 0.0 then
        endWallRun()
        if wallRunConfig.debug then print("[FPS WallRun] 종료: 지속 시간 만료") end
        return
    end
    local normal = FVector(wall.x, wall.y, 0.0):Normalize()
    local tangent = state.wallRunDirection - normal * state.wallRunDirection:Dot(normal)
    if tangent:Length() < 0.001 then endWallRun(); return end
    tangent = tangent:Normalize()
    state.wallRunDirection = tangent
    state.wallRunNormal = normal
    -- 각도 경계를 넘어도 짧은 방향으로 부드럽게 회전한다. 이동 방향은 tangent로 유지한다.
    local targetRotation = FRotator()
    targetRotation:LookDirection(tangent)
    local yaw = obj.Rotation.yaw
    local deltaYaw = (targetRotation.yaw - yaw + 180.0) % 360.0 - 180.0
    local turnBlend = 1.0 - math.exp(-math.max(0.0, wallRunConfig.turnBlendSpeed) * dt)
    local blendedYaw = math.rad(yaw + deltaYaw * turnBlend)
    -- 몸과 컨트롤러의 Yaw를 같은 보간 결과로 맞춘다.
    obj:FaceHorizontalDirection(FVector(math.cos(blendedYaw), math.sin(blendedYaw), 0.0))
    local alongWall = IsKeyDown("W") and 1.0 or 0.0
    -- v(t)=초기 상승 속도-가속도*t. 프레임 중간의 속도로 이동해 포물선 높이를 적분한다.
    local verticalSpeed = wallRunConfig.upwardSpeed
        - wallRunConfig.downwardAcceleration * (state.wallRunElapsed + dt * 0.5)
    -- 진입 높이 + maxRise에 닿으면 더 오르지 않는다 (높이 조절)
    if wallRunConfig.maxRise >= 0.0 and state.wallRunStartZ
        and obj.Location.z - state.wallRunStartZ >= wallRunConfig.maxRise then
        verticalSpeed = math.min(verticalSpeed, 0.0)
    end
    state.wallRunElapsed = state.wallRunElapsed + dt
    -- 수직 가속은 Lua에서 계산하고 엔진 중력은 중복 적용하지 않는다. 충돌/착지는 유지한다.
    local multiplier = GetGameValue("DropZoneQuickMode", 0) >= 1 and 4.0 or 1.0
    obj:OverrideAirVelocity(tangent * (alongWall * wallRunConfig.speed * multiplier)
        - normal * wallRunConfig.adhesionSpeed + FVector(0.0, 0.0, verticalSpeed), 0.0)
end

local function updateWallRunLean(dt)
    local rotation = obj.Rotation
    local target = 0.0
    if state.wallRunning and state.wallRunNormal then
        local yaw = math.rad(rotation.yaw)
        local right = FVector(-math.sin(yaw), math.cos(yaw), 0.0)
        -- 법선은 벽 바깥을 향한다. 오른쪽 벽이면 음수, 왼쪽 벽이면 양수 Roll.
        target = clamp(state.wallRunNormal:Dot(right), -1.0, 1.0) * wallRunConfig.leanAngle
    end
    local blend = 1.0 - math.exp(-math.max(0.0, wallRunConfig.leanBlendSpeed) * dt)
    state.wallRunLean = (state.wallRunLean or 0.0) + (target - (state.wallRunLean or 0.0)) * blend
    if math.abs(target - state.wallRunLean) < 0.001 then state.wallRunLean = target end
    -- 캡슐 스윕은 엔진에서 수직으로 유지하고, 액터/자식 카메라와 팔에는 Roll을 적용한다.
    obj.Rotation = FRotator(rotation.pitch, rotation.yaw, state.wallRunLean)
end

function OnFPSPlayerDead()
    if state.dead and state.deathCleaned then return end
    state.dead, state.deathCleaned = true, true
    state.footstepProgress = 0.0
    state.footstepWasFalling = nil
    state.triggerHeld = false
    if obj.SetGameplayInputEnabled then obj:SetGameplayInputEnabled(false) end
    obj:StopJumping()
    obj:StopMovement()
    state.sliding, state.wallRunning, state.sprinting = false, false, false
    state.slideRemaining, state.wallRunRemaining, state.sprintAlpha = 0.0, 0.0, 0.0
    state.crouchJumpRequested = false
    state.pendingWeapon, state.reloading, state.reloadRemaining = nil, false, 0.0
    state.weaponEquipped, state.aiming, state.aimAlpha = false, false, 0.0
    removeCameraBob()
    resetRecoil()
    state.wallRunLean = 0.0
    local rotation = obj.Rotation
    obj.Rotation = FRotator(rotation.pitch, rotation.yaw, 0.0)
    if obj.SetCapsuleAirCollisionEnabled then obj:SetCapsuleAirCollisionEnabled(false) end
    if hasCamera and cameraComponent and cameraComponent:IsValid() then
        cameraComponent.FieldOfView = aimConfig.normalFOV
    end
    if muzzleFlash and muzzleFlash:IsValid() then muzzleFlash:Deactivate() end
    if weaponGraph and weaponGraph:IsValid() then weaponGraph:Reset() end
    weaponGraph, weaponMachine = nil, nil
    SetGameValue("PlayerCanInteract", 0)
    publishHud()
end

function Tick(dt)
    if GetGameValue("PlayerDead", 0) >= 1 then
        OnFPSPlayerDead()
        return
    end
    -- 새 플레이/체력 스크립트 초기화가 FPS 초기화보다 늦어도 입력 잠금이 남지 않는다.
    if state.dead then
        state.dead = false
        if obj.SetGameplayInputEnabled then obj:SetGameplayInputEnabled(true) end
    end
    state.deathCleaned = false
    if not ready or dt <= 0.0 then return end
    -- 컷씬(CinematicPlayer) 중에는 입력·카메라를 멈추고, 끝나면 다시 플레이어 시점을 잡는다
    local hideForDropIntro = GetGameValue("DropZoneIntroHideViewModel", 0) > 0
    if hiddenForDropIntro ~= hideForDropIntro then
        hiddenForDropIntro = hideForDropIntro
        obj:SetVisible(not hiddenForDropIntro)
    end
    if GetGameValue("CinematicActive", 0) > 0 then
        state.footstepProgress = 0.0
        state.footstepWasFalling = nil
        viewTargetAssigned = false
        -- WASD는 엔진 이동 컴포넌트가 직접 읽으므로 최대 속도를 0으로 묶어 이동을 막는다 (복구는 updateMovement가 매 틱 한다)
        obj:SetMaxWalkSpeed(0.0)
        if not obj:IsFalling() then obj:StopMovement() end
        obj:StopJumping()
        state.sliding, state.crouchJumpRequested = false, false
        return
    end
    removeCameraBob()
    removeCameraRecoil()
    updateMovement(dt)
    updateWallRun(dt)
    updateWallRunLean(dt)
    updateFootsteps(dt)
    updateRecoil(dt)
    updateCamera()
    updateAim(dt)
    updateWalkBob(dt)
    updateInteraction()
    updateWeapon(dt)
    publishHud()
    -- 플레이 시작 시 컨트롤러 생성이 BeginPlay보다 늦어도 다음 Tick에서 적용된다.
    if hasCamera and not viewTargetAssigned then
        viewTargetAssigned = SetViewTargetWithBlend(obj, 0.0)
    end
end

function EndPlay()
    clearBulletDecals()
    -- 플레이 중 액터를 지울 때(메카 탑승)는 스크립트가 주인 액터를 못 찾아 SetGameValue가 실패한다
    pcall(function() SetGameValue("PlayerCanInteract", 0) end)
    if not obj:IsValid() then
        -- 이미 지워지는 중이면 액터 상태(회전·캡슐·카메라)는 되돌릴 필요도, 방법도 없다
        ready, hasCamera = false, false
        weaponMesh, weaponGraph, weaponMachine, cameraComponent, muzzleFlash = nil, nil, nil, nil, nil
        return
    end
    state.wallRunLean = 0.0
    local rotation = obj.Rotation
    obj.Rotation = FRotator(rotation.pitch, rotation.yaw, 0.0)
    if obj.SetCapsuleAirCollisionEnabled then obj:SetCapsuleAirCollisionEnabled(false) end
    state.wallRunning, state.wallRunUsed = false, false
    state.sliding, state.slideCrouchBlocked = false, false
    state.slideSprintGrace, state.slideSprintSpeed = 0.0, 0.0
    state.sprinting, state.sprintAlpha = false, 0.0
    removeCameraBob()
    resetRecoil()
    state.bobPhase, state.bobWeight = 0.0, 0.0
    state.weaponBobOffset, state.weaponBobRotation = nil, nil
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
