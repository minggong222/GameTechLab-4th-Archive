-- 애니메이션 갤러리(EnemyAnimShowcase.scene)용: 액터 이름 "모델.클립"의 애니메이션 하나를 무한 반복하고,
-- 그 클립에 연결된 파티클(공격·사망)을 실제 적 AI와 같은 시각·위치에 매 반복마다 터뜨린다.
-- AI·데미지는 없다. 애님 블루프린트 대신 스크립트 애님 그래프로 클립 하나만 재생한다.
--
-- 시각은 클립 시작부터 실제 초(재생 속도 반영). 음수면 이전 반복의 끝에서 터진다 (드론 충전처럼 공격이 애니메이션보다 먼저 시작할 때).
-- 위치 오프셋 {앞, 오른쪽, 위}는 캡슐 중심 기준 (적 스크립트의 muzzle/windupOffset과 같다).
-- 이벤트 종류:
--   { t, fx = 경로, at = {앞, 오른쪽, 위}, life }            몸 기준 위치에서 파티클
--   { t, fx = 경로, ground = 앞거리, height, life }          앞 지점 바닥 + height에서 (근접 타격)
--   { t, shot = { muzzles, shots, spread, speed, life, muzzleFx, trail, trailHeight, impact } }  지면 발사체 연출

local FRAME30 = 1.0 / 30.0

local MECH_SHOT = { shots = 3, spread = 12.0, speed = 11.0, life = 1.0,
    muzzleFx = "Particles/EnemyMechShotgunBlast.particle", trail = "Particles/EnemyMechPelletTrail.particle",
    trailHeight = 1.2, impact = "Particles/EnemyMechImpact.particle" }
local DRONE_SHOT = { shots = 1, speed = 6.5, life = 3.2,
    muzzleFx = "Particles/EnemyDroneOrbBurst.particle", trail = "Particles/EnemyDroneOrbTrail.particle",
    trailHeight = 1.4, impact = "Particles/EnemyDroneImpact.particle" }
local TOILET_SHOT = { shots = 1, speed = 15.0, life = 1.2,
    muzzleFx = "Particles/EnemyToiletMechMuzzle.particle", trail = "Particles/EnemyToiletMechTracer.particle",
    trailHeight = 1.1, impact = "Particles/EnemyToiletMechImpact.particle" }

local function Shot(base, muzzles)
    local s = { muzzles = muzzles }
    for k, v in pairs(base) do s[k] = v end
    return s
end

local EXPLOSION = "Particles/EnemyRobotExplosion.particle"

-- 클립별 재생 속도와 파티클 (애님 블루프린트·적 스크립트와 같은 값). 여기 없는 클립은 속도 1, 파티클 없음.
local CLIPS = {
    -- RangedMech.lua: 양팔 위 포 → 아래 포 순서로 산탄
    ["EnemyMech.DeformationSystem_Fire"] = { events = {
        { t = 18.5 * FRAME30, shot = Shot(MECH_SHOT, { { 1.0, 0.72, -0.06 }, { 1.0, -0.72, -0.06 } }) },
        { t = 28.5 * FRAME30, shot = Shot(MECH_SHOT, { { 1.0, 0.43, -0.38 }, { 1.0, -0.43, -0.38 } }) },
    } },
    ["EnemyMech.DeformationSystem_Death"] = { events = { { t = 0.0, fx = EXPLOSION, at = { 0, 0, 0 }, life = 3.0 } } },

    -- RangedDrone.lua: 애니메이션 0.3초 전부터 충전, 11.5프레임에 구체 발사
    ["EnemyDrone.Rig_Fire"] = { events = {
        { t = -0.3, fx = "Particles/EnemyDroneCharge.particle", at = { 0.7, 0, 0 }, life = 1.2 },
        { t = 11.5 * FRAME30, shot = Shot(DRONE_SHOT, { { 0.7, 0.0, 0.0 } }) },
    } },

    -- MeleeWarrior.lua: Slash를 1.8배속, 45프레임(24fps)에 베기
    ["EnemyWarrior.Armature_Slash"] = { rate = 1.8, events = {
        { t = 0.0, fx = "Particles/EnemyWarriorCharge.particle", at = { 0.3, 0.4, 0.9 }, life = 1.4 },
        { t = 45 / 24 / 1.8, fx = "Particles/EnemyWarriorSlash.particle", ground = 1.3, height = 0.9, life = 2.0 },
    } },

    -- MeleeSpider.lua: Attack 1.6배속, 39프레임(24fps)에 바닥 찍기
    ["EnemySpider.Armature_Attack"] = { rate = 1.6, events = {
        { t = 39 / 24 / 1.6, fx = "Particles/EnemySpiderSlam.particle", ground = 1.4, height = 0.1, life = 2.0 },
    } },
    ["EnemySpider.Armature_Dead"] = { events = { { t = 0.0, fx = "Particles/EnemySpiderDeath.particle", at = { 0, 0, 0 }, life = 3.0 } } },

    -- MeleeToiletMech.lua: Attack1 1.6배속, 54프레임(30fps)에 내려치기
    ["EnemyToiletMech.root_Attack1"] = { rate = 1.6, events = {
        { t = 0.0, fx = "Particles/EnemyToiletMechCharge.particle", at = { 0.2, -0.8, 0.0 }, life = 1.4 },
        { t = 54 / 30 / 1.6, fx = "Particles/EnemyToiletMechSmash.particle", ground = 1.5, height = 0.2, life = 2.0 },
    } },
    -- RangedToiletMech.lua: Attack6Shoot 3프레임부터 6프레임마다 좌우 번갈아 10발
    ["EnemyToiletMech.root_Attack6Shoot"] = { events = (function()
        local list = {}
        for k = 0, 9 do
            local side = (k % 2 == 0) and 0.8 or -0.8
            list[#list + 1] = { t = (3 + 6 * k) * FRAME30, shot = Shot(TOILET_SHOT, { { 0.9, side, -0.34 } }) }
        end
        return list
    end)() },
    ["EnemyToiletMech.root_Death1"] = { events = { { t = 0.0, fx = EXPLOSION, at = { 0, 0, 0 }, life = 3.0 } } },

    -- BossGolem.lua: 판정 시각·위치 표시 (보스 스크립트는 impactFx가 비어 있어 바닥 데칼만 쓴다. 여기서는 타이밍이 보이게 파티클로)
    -- 약공격 3타 콤보: 정타 0.30 / 역타 0.93 / 훅 1.57초
    ["BossGolem.root_ComboLight"] = { events = {
        { t = 0.30, fx = "Particles/EnemyWarriorImpact.particle", ground = 1.4, height = 1.0, life = 1.5 },
        { t = 0.93, fx = "Particles/EnemyWarriorImpact.particle", ground = 1.6, height = 1.0, life = 1.5 },
        { t = 1.57, fx = "Particles/EnemyToiletMechSmash.particle", ground = 2.2, height = 1.0, life = 2.0 },
    } },
    -- 강공격 점프 내려찍기: 1.02초 착지, 몸 앞 2.3m 바닥 (갤러리에서는 제자리에서 뛴다. 실제 보스는 플레이어 쪽으로 날아간다)
    ["BossGolem.root_HammerSlam"] = { events = {
        { t = 1.02, fx = "Particles/EnemyToiletMechSmash.particle", ground = 2.3, height = 0.1, life = 2.0 },
        { t = 1.02, fx = "Particles/EnemySpiderSlam.particle", ground = 2.3, height = 0.1, life = 2.0 },
    } },
    -- 기절: 1.1초에 털썩 주저앉으며 망치를 바닥에 떨군다
    ["BossGolem.root_Groggy"] = { events = {
        { t = 1.0, fx = "Particles/EnemySpiderSlam.particle", ground = 1.0, height = 0.1, life = 2.0 },
    } },
    -- 강공격 도약 강타 (Attack4): 1.40초, 시작 위치 앞 4.3m (갤러리에서는 루트 모션 없이 메시만 앞으로 나간다)
    ["BossGolem.root_Attack4"] = { events = {
        { t = 1.40, fx = "Particles/EnemyToiletMechSmash.particle", ground = 4.3, height = 0.1, life = 2.0 },
        { t = 1.40, fx = "Particles/EnemySpiderSlam.particle", ground = 4.3, height = 0.1, life = 2.0 },
    } },
    -- 약공격 휘두르기 (GolemSweep = Attack1): 0.97초 큰 가로 휘두르기
    ["BossGolem.root_Attack1"] = { events = {
        { t = 0.97, fx = "Particles/EnemyWarriorImpact.particle", ground = 2.2, height = 1.6, life = 1.5 },
    } },
    -- 약공격 빠른 2연타 (GolemQuickJab = Attack3): 0.30 / 0.93초
    ["BossGolem.root_Attack3"] = { events = {
        { t = 0.30, fx = "Particles/EnemyWarriorImpact.particle", ground = 1.4, height = 1.0, life = 1.5 },
        { t = 0.93, fx = "Particles/EnemyWarriorImpact.particle", ground = 1.6, height = 1.0, life = 1.5 },
    } },
    -- 약공격 발 구르기: 0.68초 왼발이 바닥을 찍는다 (실제 보스는 주변 3.4m를 밀어낸다)
    ["BossGolem.root_Stomp"] = { events = {
        { t = 0.68, fx = "Particles/EnemySpiderSlam.particle", ground = 0.5, height = 0.1, life = 2.0 },
    } },
    -- 강공격 지면 충격파: 1.02초 제자리 내려찍기 (실제 보스는 여기서 충격파 줄을 보낸다)
    ["BossGolem.root_HammerPound"] = { events = {
        { t = 1.02, fx = "Particles/EnemyToiletMechSmash.particle", ground = 2.35, height = 0.1, life = 2.0 },
        { t = 1.02, fx = "Particles/EnemySpiderSlam.particle", ground = 2.35, height = 0.1, life = 2.0 },
    } },
    -- 강공격 2연속 내려찍기: 0.72초 앞 오른쪽, 1.52초 정면 멀리
    ["BossGolem.root_DoublePound"] = { events = {
        { t = 0.72, fx = "Particles/EnemySpiderSlam.particle", ground = 2.2, height = 0.1, life = 2.0 },
        { t = 1.52, fx = "Particles/EnemyToiletMechSmash.particle", ground = 2.6, height = 0.1, life = 2.0 },
        { t = 1.52, fx = "Particles/EnemySpiderSlam.particle", ground = 2.6, height = 0.1, life = 2.0 },
    } },
    -- 강공격 회전 후려치기: 0.60~1.10초 한 바퀴 (망치가 오른쪽 → 앞 → 왼쪽 → 뒤)
    ["BossGolem.root_Spin"] = { events = {
        { t = 0.75, fx = "Particles/EnemyWarriorImpact.particle", at = { 2.2, 0.0, 0.0 }, life = 1.0 },
        { t = 0.88, fx = "Particles/EnemyWarriorImpact.particle", at = { 0.0, -2.2, 0.0 }, life = 1.0 },
        { t = 1.00, fx = "Particles/EnemyWarriorImpact.particle", at = { -2.2, 0.0, 0.0 }, life = 1.0 },
    } },
}

-- 기본 경로(FBX/모델/모델_클립.anim.bin)와 다른 모델. 이름의 "_"는 파일 이름의 공백으로 바꾼다
local CLIP_PATHS = {
    Zombie = "Models/Zombie/AS_Zombie %s.anim.bin",
}

local loopLength
local loopTime
local events          -- { time(0~loopLength), event }
local projectiles = {}

local function Forward()
    local f = obj:GetForwardVector()
    local h = FVector(f.x, f.y, 0.0)
    if h:Length() < 0.001 then return FVector(1.0, 0.0, 0.0) end
    return h:Normalize()
end

local function Rotate(direction, degrees)
    local r = math.rad(degrees)
    local c, s = math.cos(r), math.sin(r)
    return FVector(direction.x * c - direction.y * s, direction.x * s + direction.y * c, 0.0)
end

local function Offset(offset)
    local forward = Forward()
    local right = FVector(-forward.y, forward.x, 0.0)
    return obj.Location + forward * offset[1] + right * (offset[2] or 0.0) + FVector(0.0, 0.0, offset[3] or 0.0)
end

local function GroundZ(point)
    local hit = RaycastGround(FVector(point.x, point.y, point.z + 2.0), FVector(0.0, 0.0, -1.0), 20.0)
    if hit then return hit.Position.z end
    return obj.Location.z - 1.5
end

local function Spawn(path, location, direction, life)
    if not path then return nil end
    -- 엔진 함수는 부른 스크립트의 environment로 월드를 찾으므로 pcall에 직접 넘기지 않고 함수로 감싼다
    local ok, actor = pcall(function()
        return SpawnParticle(path, location,
            FRotator(0.0, math.deg(math.atan(direction.y, direction.x)), 0.0), { lifetime = life or 2.0 })
    end)
    if not ok then
        print("[AnimShowcase] particle failed: " .. tostring(actor))
        return nil
    end
    return actor
end

local function Fire(shot)
    local forward = Forward()
    local n = math.max(1, shot.shots or 1)
    for _, muzzle in ipairs(shot.muzzles) do
        local from = Offset(muzzle)
        Spawn(shot.muzzleFx, from, forward, 1.5)
        local groundZ = GroundZ(from)
        for i = 1, n do
            local direction = Rotate(forward, (i - (n + 1) / 2) * (shot.spread or 0.0))
            local p = { pos = FVector(from.x, from.y, groundZ + shot.trailHeight), direction = direction,
                speed = shot.speed, remaining = shot.life, impact = shot.impact }
            p.trail = Spawn(shot.trail, p.pos, direction, shot.life + 0.8)
            projectiles[#projectiles + 1] = p
        end
    end
end

local function Trigger(event)
    local forward = Forward()
    if event.shot then
        Fire(event.shot)
    elseif event.ground then
        local center = obj.Location + forward * event.ground
        Spawn(event.fx, FVector(center.x, center.y, GroundZ(center) + (event.height or 0.0)), forward, event.life)
    else
        Spawn(event.fx, Offset(event.at or { 0, 0, 0 }), forward, event.life)
    end
end

local function UpdateProjectiles(dt)
    for i = #projectiles, 1, -1 do
        local p = projectiles[i]
        p.pos = p.pos + p.direction * (p.speed * dt)
        p.remaining = p.remaining - dt
        if p.trail and p.trail:IsValid() then p.trail.Location = p.pos end
        if p.remaining <= 0.0 then
            Spawn(p.impact, p.pos, p.direction, 1.5)
            table.remove(projectiles, i)
        end
    end
end

local function Setup()
    local model, clip = string.match(obj.Name, "^([^%.]+)%.(.+)$")
    if not model then
        print("[AnimShowcase] actor name must be Model.Clip: " .. obj.Name)
        return
    end
    local info = CLIPS[obj.Name] or {}
    local rate = info.rate or 1.0

    local graph = obj:CreateAnimGraph()
    local pattern = CLIP_PATHS[model] or "FBX/%s/%s_%s.anim.bin"
    local sequence = graph:LoadSequence(CLIP_PATHS[model] and string.format(pattern, (clip:gsub("_", " ")))
        or string.format(pattern, model, model, clip))
    if not sequence then
        print("[AnimShowcase] clip not found: " .. obj.Name)
        return
    end
    graph:SetRoot(graph:SequencePlayer(sequence, { Loop = true, PlayRate = rate }))

    loopLength = math.max(0.05, sequence.Length / rate)
    loopTime = 0.0
    events = {}
    for _, event in ipairs(info.events or {}) do
        events[#events + 1] = { time = event.t % loopLength, event = event }
    end
end

function BeginPlay()
    Setup()
end

function OnReload()
    Setup()
end

function Tick(dt)
    UpdateProjectiles(dt)
    if not loopLength then return end
    local previous = loopTime
    loopTime = loopTime + dt
    for _, e in ipairs(events) do
        -- 이번 프레임 구간 (previous, loopTime]에 든 이벤트를 터뜨린다 (반복 경계를 넘을 때도)
        local t = e.time
        if (t > previous and t <= loopTime) or (t + loopLength > previous and t + loopLength <= loopTime) then
            Trigger(e.event)
        end
    end
    if loopTime >= loopLength then loopTime = loopTime - loopLength end
end
