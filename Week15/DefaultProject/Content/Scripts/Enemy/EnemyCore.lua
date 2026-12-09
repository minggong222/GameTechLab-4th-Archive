-- 적 공통 모듈: 어빌리티 시스템(GAS) 준비, 피격(경직 저항 포함), 사망, 대상 탐색, 이동, 공격 예고, 지면 발사체, 연출.
-- 사용: local Core = require("Enemy/EnemyCore")
-- require는 부른 스크립트의 environment에서 실행되고 거기서 캐시되므로, 아래 지역 변수는 액터마다 따로 있다.
--
-- ===== GAS =====
--   Core.Setup이 이 적의 ASC를 만든다 (어트리뷰트 셋 GAS/Combat.lua의 Combat.Set, 필요하면 cfg.attributeSet으로 바꾼다).
--     Health/MaxHealth ← cfg.maxHealth, MoveSpeed ← cfg.walkSpeed, Poise ← cfg.poise, AttackPower ← cfg.attackPower
--   MoveSpeed가 바뀌면 (버프·디버프 이펙트 포함) MaxWalkSpeed에 바로 반영한다.
--   경직은 GE_Stun(State.Stunned), 무적은 State.Invulnerable, 죽음은 State.Dead 태그다.
--   공격은 각 두뇌(MeleeBrain/RangedBrain/BossRobot)가 Ability로 정의해 Core.GetAbilitySystem()에 준다.
--   Core.InstallMessages()를 부르면 GetAbilitySystem/OnDamage/IsDead/Heal/OnHit 메시지를 받는다.
--
-- ===== 데미지 규약 =====
--   GAS/Combat.lua 맨 위를 본다. 요약:
--   피해 주기 : Combat.ApplyDamage(instigator, target, amount, direction) 또는 Core.DamageInRadius(...)
--               예전 방식 target:SendMessage("OnDamage", amount, instigator, direction)도 그대로 된다.
--   생존 확인 : Core.IsAlive(actor)
--   태그     : 적은 "Enemy", 플레이어는 "Player". 죽은 적은 "Enemy"를 떼고 "Dead"를 붙인다 (액터 태그).
--               EnemySpawner 풀에서 나온 적은 "Pooled"도 붙어 있다: 죽어도 SetLifeSpan으로 지우지 않고,
--               스포너가 시체를 숨겼다가 스크립트를 다시 시작해 재사용한다 (Core.Setup이 상태를 모두 초기화한다).
--   게임 값   : 일반 적이 죽을 때마다 GetGameValue("EnemyKilled")를 1 올린다 (cfg.countKill = false면 안 올림).
--               cfg.healthKey가 있으면 체력 비율(0~1)을 그 이름으로 계속 써 둔다 (보스 체력바용).
--
-- 플레이어 공격 스크립트에서 쓰는 예:
--   local Core = require("Enemy/EnemyCore")
--   Core.DamageInRadius(obj.Location + obj:GetForwardVector() * 1.0, 1.2, "Enemy", 1, obj)

local AbilitySystem = require("GAS/AbilitySystem")
local Combat = require("GAS/Combat")

local Core = {}

-- true면 피해·사망·상태 변화를 로그에 남긴다 (테스트용)
Core.DEBUG = true
function Core.Log(message)
    if Core.DEBUG then print("[Enemy] " .. obj.Name .. " " .. message) end
end

local DEFAULTS = {
    maxHealth = 5,
    mechaDamageTaken = 4.0,     -- 메카에게 맞을 때 받는 피해 배율. 잡몹은 메카 검 한 번(2.5×4=10)에 쓸리게. 보스는 1
    walkSpeed = 400.0,          -- CharacterMovement 단위(cm/s)
    detectionRadius = 40.0,     -- 이 안의 대상만 쫓는다
    loseRadius = 60.0,          -- 쫓던 대상이 이보다 멀어지면 포기
    targetTag = "Player",
    retargetInterval = 0.5,     -- 대상을 다시 찾는 간격 (초)
    -- 인지·이동 (Core.UpdateTarget / Core.ChaseTo). 일반 적 두뇌(MeleeBrain·RangedBrain)가 켠다
    requireSight = false,       -- true면 벽 너머의 대상은 찾지 않는다 (맞으면 바로 알아챈다)
    closeSenseRadius = 10.0,     -- requireSight여도 이 거리 안이면 보지 않고도 알아챈다
    noticeWhenSeen = true,      -- 플레이어 화면에 보이면(플레이어가 발견하면) 감지 반경·시야와 상관없이 바로 플레이어를 쫓는다
    noticeWhenSeenRadius = 100.0, -- 그래도 이보다 멀면 화면에 보여도 알아채지 않는다 (m)
    memoryTime = 6.0,           -- 대상이 시야에서 사라진 뒤 마지막으로 본 곳을 쫓는 시간 (초)
    eyeHeight = 0.6,            -- 시야 레이를 쏘는 높이 (캡슐 중심 기준, m)
    useNavigation = true,       -- 내비메시가 있으면 경로를 따라 쫓는다. 없으면 벽을 피해 조향한다
    -- 어그로·경보 (Core.Aggro / Core.AlertInRadius)
    chaseForever = true,        -- 한 번 대상을 찾으면 거리·시야와 상관없이 대상이 죽을 때까지 지금 위치로 쫓는다
    aggroTime = 15.0,           -- 맞거나 경보를 받으면 이 시간 동안 대상 위치를 알고 쫓는다 (시야·memoryTime 무시)
    aggroLoseRadius = 80.0,     -- 어그로 중에는 loseRadius 대신 이 거리까지 쫓는다
    alertRadius = 15.0,         -- 대상을 찾거나 맞으면 이 반경 안의 다른 적에게도 알린다 (0이면 안 알림)
    ignoreAlerts = false,       -- true면 경보(OnAlert)를 받아도 반응하지 않는다 (보스)
    turnRate = 720.0,           -- 초당 최대 회전(도). FaceLocation이 몸을 순간이동시키지 않고 이 속도로 돌린다 (0이면 즉시)
    separationRadius = 2.4,     -- 이 거리 안의 다른 적과 서로 밀어낸다 (줄줄이 붙지 않게). 캡슐 지름(1.7m)보다 커야 닿기 전에 벌어진다
    separationWeight = 0.7,     -- 경로 이동 중에도 이 세기로 밀어낸다 (같은 길로 오는 적끼리 겹쳐 버벅이지 않게)
    hitStun = 0.35,             -- 경직이 걸렸을 때 움직이지 않는 시간 (초)
    knockback = 5.5,            -- 경직이 걸렸을 때 Launch 세기. 0이면 밀리지 않는다
    poise = 0,                  -- 경직 저항(Poise 어트리뷰트): 누적 피해가 이 값을 넘을 때만 경직·넉백. 0이면 매번
    poiseResetTime = 2.0,       -- 이 시간 동안 안 맞으면 누적 피해를 비운다
    attackPower = 1,            -- 주는 피해 배율 (AttackPower 어트리뷰트)
    attributeSet = nil,         -- 어트리뷰트 셋 (기본 Combat.Set). 보스처럼 어트리뷰트를 더할 때
    attributes = nil,           -- 어트리뷰트 셋의 초기값을 더 덮는다 (예: { WindupScale = 1 })
    deathLifeSpan = 2.0,        -- 죽고 나서 이 시간 뒤 액터를 지운다 (풀에 든 적은 스포너 CorpseTime)
    countKill = true,           -- 죽을 때 EnemyKilled 값을 올릴지 (보스는 false)
    healthKey = nil,            -- 체력 비율을 써 둘 게임 값 이름 (선택)
    animLock = false,           -- true면 공격·피격 애니메이션 재생 중엔 이동·회전하지 않는다 (일반 적 두뇌가 켠다. 보스는 패턴 중 이동하므로 끔)

    hitMontage = nil,           -- 피격 몽타주 경로 (선택)
    deathMontage = nil,         -- 래그돌이 안 될 때 쓸 사망 몽타주 경로 (선택)
    ragdollOnDeath = true,      -- false면 래그돌 없이 애님 블루프린트의 Death 상태(IsDead) 애니메이션으로 쓰러진다
    hitSound = nil,             -- 피격 사운드 경로, 또는 경로 목록 (하나를 무작위로 고른다) (선택)
    hitVolume = 1.0,
    hitSoundPitch = nil,        -- 피격음 높이: 숫자 또는 { 최소, 최대 } (기본 { 0.9, 1.12 }에서 무작위)
    hitSoundCooldown = 0.07,    -- 피격음 최소 간격 (초). 연사에 맞을 때 소리가 겹쳐 뭉개지지 않게
    deathSound = nil,           -- 사망 사운드 경로 또는 목록 (선택)
    deathVolume = 1.0,
    hitFx = nil,                -- 맞을 때 켤, 이 액터에 붙은 파티클 컴포넌트 이름 (선택, 에디터에서 붙인다)
    deathFx = nil,              -- 죽을 때 켤 파티클 컴포넌트 이름 (선택)
    hitParticle = nil,          -- 피해를 받을 때마다 맞은 자리(spec.context.hitPoint, 없으면 몸 가운데)에 띄울 파티클 에셋 경로 (선택)
    hitParticleOffset = 0.4,    -- 맞은 자리에서 때린 쪽으로 이만큼(m) 당겨 띄운다. 총알은 몸 속 뼈 바디에 맞아서 그대로 두면 메시에 가려 안 보인다
                                -- 그래도 캡슐 바깥(때린 쪽)까지는 꺼내서 띄운다 (큰 적은 메시가 두꺼워 0.4m로는 묻힌다)
    deathParticleLifetime = 2.0, -- deathParticle 액터를 지우기까지의 시간 (초). 연기 파티클 수명(~1.1초)보다 길어야 끝까지 보인다
    deathParticle = nil,        -- 죽을 때 몸 위치에 띄울 파티클 에셋 경로 (선택, 예: "Particles/EnemyRobotExplosion.particle")
    hitShake = 0.0,             -- 맞을 때 카메라 흔들림 세기. 0이면 안 흔든다
    deathShake = 0.0,
    deathHitStop = 0.0,         -- 죽을 때 히트스톱 시간 (초)
    hitParticleExtra = nil,     -- hitParticle과 같은 자리에 같이 띄울 파티클 경로 목록 (선택)
    hitHitStop = 0.0,           -- 맞을 때 히트스톱 시간 (초). 0이면 안 멈춘다
    hitHitStopCooldown = 0.2,   -- 피격 히트스톱 최소 간격 (초)
    hitHitStopDilation = 0.08,  -- 히트스톱 동안 시간 배율
    hitHitStopBigDamage = nil,  -- 이 피해 이상이면 히트스톱을 두 배로 (검·검기 같은 큰 한 방)
}

-- 예고·발사체 데칼 텍스처
Core.RING_TEXTURE = "Textures/ShockwaveRing.png"
Core.ORB_TEXTURE = "Textures/Particles/EnergyOrb.png"
Core.COLOR_DANGER = { 1.0, 0.15, 0.1, 0.85 }
Core.COLOR_WARN = { 1.0, 0.6, 0.1, 0.8 }
Core.COLOR_BOLT = { 1.0, 0.3, 0.9, 1.0 }

local atan2 = math.atan2 or math.atan

local cfg = {}
local asc = nil
local target = nil
local retargetTimer = 0.0
local poiseDamage = 0.0
local poiseTimer = 0.0
local projectiles = {}
-- 인지·이동 상태 (아래 "인지·이동" 절)
local navState = "unknown"      -- "unknown" | "ok" | "none" (이 액터에서 내비 이동이 되는지)
local navRepathTimer = 0.0
local navGoal = nil
local navMoving = false
local navFailStatus = nil       -- 마지막으로 로그에 남긴 경로 실패 이유 (같은 이유는 한 번만 찍는다)
local sightCache = {}           -- [UUID] = { time, visible }
local lastSeenLocation = nil
local lastSeenTime = -1000.0
local steerTimer = 0.0
local steerDirection = nil
local separation = FVector(0, 0, 0)       -- 실제로 쓰는 분리 힘 (매 프레임 separationGoal 쪽으로 부드럽게 따라간다)
local separationGoal = FVector(0, 0, 0)   -- 0.15초마다 다시 계산한 분리 힘
local separationTimer = 0.0
local frameDt = 0.016                     -- Core.Tick이 받은 이번 프레임 시간 (FaceLocation 회전 속도용)
local stuckTimer = 0.0
local stuckCheckLocation = nil
local unstickTimer = 0.0
local unstickDirection = nil
local aggroUntil = -1000.0      -- 이 시각까지 대상 위치를 안다 (맞았거나 경보를 받았다)
local nextAlertTime = 0.0       -- 다른 적에게 다시 알릴 수 있는 시각
local navProgressTimer = 0.0    -- 경로 이동 중 끼임 검사
local navProgressLocation = nil
local navBlockedTimer = 0.0     -- 0보다 크면 경로 이동을 쉬고 조향으로 빠져나온다
local onDamaged, onDeath, onStagger -- 각 적 스크립트가 넘기는 콜백

-- ---------- 내부 도구 ----------

local function Horizontal(v)
    return FVector(v.x, v.y, 0.0)
end
Core.Horizontal = Horizontal

local IsAlive = Combat.IsAlive
Core.IsAlive = IsAlive

local function WriteHealth()
    if cfg.healthKey and asc then
        SetGameValue(cfg.healthKey, Core.GetHealthRatio())
    end
end

-- ---------- 연출 (모두 실패해도 적 동작은 멈추지 않는다) ----------

function Core.PlayMontage(path, rate)
    if not path then return end
    local ok, err = pcall(function()
        local graph = obj:GetAnimGraph()
        if graph then graph:PlayMontage(path, rate or 1.0) end
    end)
    if not ok then print("[EnemyCore] " .. obj.Name .. " montage failed: " .. tostring(err)) end
end

-- 애님 블루프린트의 Bool 변수를 켠다. 상태에 들어가면 블루프린트의 OnEnter가 다시 끈다.
-- 좀비·BossBull 블루프린트 공통: IsAttacking(공격), IsHit(피격), IsDead(사망). BossBull만: IsRaging(포효), IsCasting(포격)
function Core.Anim(variable)
    pcall(function()
        local graph = obj:GetAnimGraph()
        if graph then graph:SetBool(variable, true) end
    end)
end

-- 파티클 에셋을 월드에 띄운다. 만든 액터를 돌려준다 (실패하거나 path가 없으면 nil).
-- 돌려받은 액터의 Location을 옮기면 따라다닌다. lifetime 뒤에 저절로 지워진다.
function Core.SpawnFx(path, location, direction, lifetime)
    if not path then return nil end
    local actor
    local ok, err = pcall(function()
        local rotation = FRotator()
        if direction then
            rotation = FRotator(0.0, math.deg(atan2(direction.y, direction.x)), 0.0)
        end
        actor = SpawnParticle(path, location, rotation, { lifetime = lifetime or 2.0 })
    end)
    if not ok then print("[EnemyCore] particle failed: " .. tostring(err)) end
    return actor
end

function Core.PlaySound(path, location, volume, pitch)
    if not path then return end
    -- 경로 목록을 주면 그중 하나를 고른다 (같은 소리 반복이 덜 거슬리도록)
    if type(path) == "table" then
        if #path == 0 then return end
        path = path[math.random(#path)]
    end
    -- 엔진 함수는 부른 스크립트의 environment로 액터를 찾으므로 pcall에 직접 넘기지 말고 함수로 감싼다
    pcall(function() PlaySoundAtLocation(path, location or obj.Location, volume or 1.0, pitch or 1.0) end)
end

-- 이 액터에 붙은 파티클(또는 다른) 컴포넌트를 처음부터 다시 켠다.
function Core.ActivateFx(componentName)
    if not componentName then return end
    pcall(function()
        local component = GetComponentByName(componentName)
        if component then component:Activate(true) end
    end)
end

-- 일반 몹(피격·사망·공격)은 화면을 흔들지 않는다: 보스 스크립트만 require 뒤 Core.ALLOW_SHAKE = true로 켠다 (require는 스크립트마다 사본).
-- 플레이어·메카·점령·포털 흔들림은 각자 StartCameraShake를 직접 불러서 이 스위치와 상관없다
Core.ALLOW_SHAKE = false
function Core.Shake(scale)
    if Core.ALLOW_SHAKE and scale and scale > 0.0 then pcall(function() StartCameraShake(scale) end) end
end

function Core.HitStop(duration, dilation)
    if duration and duration > 0.0 then pcall(function() StartHitStop(duration, dilation or 0.05) end) end
end

-- 피격 연출 쿨다운용 시계 (Core.Tick이 올린다). 연사 무기에 맞을 때 소리·히트스톱이 겹쳐 터지지 않게 한다
local feelClock = 0.0
local nextHitSoundAt = 0.0
local nextHitStopAt = 0.0
local function RandomRange(range, default)
    if type(range) == "number" then return range end
    range = range or default
    return range[1] + (range[2] - range[1]) * math.random()
end

local function GroundAt(location)
    local hit = RaycastGround(location + FVector(0, 0, 3.0), FVector(0, 0, -1), 10.0)
    return hit and hit.Position or location
end
Core.GroundAt = GroundAt

local function DownRotation()
    local rotation = FRotator()
    rotation:LookDirection(FVector(0, 0, -1))
    return rotation
end

-- 바닥 데칼 하나를 띄운다. 만든 데칼 액터를 돌려준다 (실패하면 nil).
-- fade = { delay, fadeIn, visible, fadeOut }
function Core.SpawnGroundDecal(center, radius, lifetime, color, texture, fade)
    local decal
    local ok, err = pcall(function()
        decal = SpawnActor("DecalActor", GroundAt(center) + FVector(0, 0, 0.5), DownRotation(), { lifetime = lifetime })
        if not decal then return end
        color = color or Core.COLOR_DANGER
        decal:SetDecalTexture(texture or Core.RING_TEXTURE, color[1], color[2], color[3], color[4])
        decal:SetDecalSize(FVector(2.0, radius * 2.0, radius * 2.0))
        fade = fade or { 0.0, lifetime * 0.3, lifetime * 0.7, 0.0 }
        decal:SetDecalFade(fade[1], fade[2], fade[3], fade[4])
    end)
    if not ok then print("[EnemyCore] decal failed: " .. tostring(err)) end
    return decal
end

-- 공격 예고 데칼(ShowTelegraph / ShowLineTelegraph)을 띄울지. 지금은 끈다 (공격 방향을 바닥에 보여 주지 않는다).
-- 공격이 아닌 표시(메카 강하 착지 지점 등)는 force = true로 부르면 계속 뜬다
Core.SHOW_ATTACK_TELEGRAPHS = false

-- 원형 공격 예고: 바깥 고리(범위)와 안에서 커지는 고리(남은 시간)를 함께 보여 준다.
function Core.ShowTelegraph(center, radius, duration, color, force)
    if not Core.SHOW_ATTACK_TELEGRAPHS and not force then return end
    color = color or Core.COLOR_DANGER
    Core.SpawnGroundDecal(center, radius, duration, color, Core.RING_TEXTURE, { 0.0, 0.1, duration - 0.1, 0.0 })
    -- 커지는 안쪽 고리: 단계별로 작은 고리를 띄워 차오르는 느낌을 낸다
    local steps = 3
    for i = 1, steps do
        local delay = duration * (i - 1) / steps
        local inner = radius * i / (steps + 1)
        Core.SpawnGroundDecal(center, inner, duration, { color[1], color[2], color[3], color[4] * 0.6 },
            Core.RING_TEXTURE, { delay, 0.05, math.max(0.0, duration - delay - 0.05), 0.0 })
    end
end

-- 직선 공격 예고: 시작점에서 방향으로 length만큼 작은 고리를 늘어놓는다.
function Core.ShowLineTelegraph(from, direction, length, width, duration, color, force)
    if not Core.SHOW_ATTACK_TELEGRAPHS and not force then return end
    direction = Horizontal(direction):Normalize()
    local count = math.max(2, math.floor(length / (width * 1.2)))
    for i = 0, count do
        local point = from + direction * (length * i / count)
        Core.SpawnGroundDecal(point, width * 0.5, duration, color or Core.COLOR_WARN, Core.RING_TEXTURE,
            { duration * 0.4 * i / count, 0.1, duration * (1.0 - 0.4 * i / count) - 0.1, 0.0 })
    end
end

-- ---------- 설정 ----------

local OnDamaged, Die -- 아래 피해·사망 절에서 정의한다

-- config의 값이 기본값을 덮고, SpawnActor의 args가 다시 그 위를 덮는다 (스포너가 웨이브별로 체력을 올리는 등).
-- callbacks: { onDamaged = function(amount, instigator, direction) end,
--              onStagger = function() end,       -- 경직이 걸렸을 때
--              onDeath = function(instigator) end }
-- ASC를 새로 만든다. 두뇌는 그 뒤에 Core.GetAbilitySystem()에 어빌리티를 준다.
function Core.Setup(config, callbacks)
    cfg = {}
    for k, v in pairs(DEFAULTS) do cfg[k] = v end
    for k, v in pairs(config or {}) do cfg[k] = v end
    local args = GetSpawnArgs()
    if type(args) == "table" then
        for k, v in pairs(args) do cfg[k] = v end
    end

    callbacks = callbacks or {}
    onDamaged = callbacks.onDamaged
    onStagger = callbacks.onStagger
    onDeath = callbacks.onDeath

    Core.ClearProjectiles()
    if asc then asc:CancelAllAbilities() end
    target = nil
    retargetTimer = 0.0
    poiseDamage = 0.0
    Core.ResetMovement()
    poiseTimer = 0.0

    local values = {
        MaxHealth = cfg.maxHealth,
        Health = cfg.maxHealth,
        MoveSpeed = cfg.walkSpeed,
        Poise = cfg.poise,
        AttackPower = cfg.attackPower,
    }
    for k, v in pairs(cfg.attributes or {}) do values[k] = v end
    asc = AbilitySystem.New(obj, { attributeSet = cfg.attributeSet or Combat.Set, values = values })
    asc.mechaDamageTaken = cfg.mechaDamageTaken or 1.0 -- 메카에게 맞을 때 받는 피해 배율 (Combat GE_Damage)
    asc:On("AttributeChanged", function(name, value)
        if name == "MoveSpeed" then
            Core.SetWalkSpeed(value)
        elseif name == "Health" or name == "MaxHealth" then
            WriteHealth()
        end
    end)
    asc:On("Damaged", OnDamaged)
    asc:On("Died", Die)
    -- 피격 연출 (GE_Damage의 Cue.Hit). 죽는 타격에도 나온다
    asc:RegisterCue("Cue.Hit", function()
        if cfg.hitSound and feelClock >= nextHitSoundAt then
            nextHitSoundAt = feelClock + (cfg.hitSoundCooldown or 0.07)
            Core.PlaySound(cfg.hitSound, obj.Location, cfg.hitVolume or 1.0,
                RandomRange(cfg.hitSoundPitch, { 0.9, 1.12 }))
        end
        Core.ActivateFx(cfg.hitFx)
        Core.Shake(cfg.hitShake)
    end)

    obj:AddTag("Enemy")
    obj:RemoveTag("Dead")
    -- 메카(C++)의 검·검기도 맞도록 받개를 단다. 맞으면 아래 OnMechaHit이 GE_Damage로 바꾼다
    pcall(function()
        obj:AddMechaHitReceiver()
        obj:SetMechaHitReceiverEnabled(true)
    end)
    Core.SetWalkSpeed(asc:Get("MoveSpeed"))
    Core.Log("ready at " .. tostring(obj.Location))
    WriteHealth()
    return cfg
end

function Core.Config() return cfg end
function Core.GetAbilitySystem() return asc end

-- GetAbilitySystem / OnDamage / IsDead / Heal (GAS/Combat.lua)와 OnHit(기존 C++ 총알)을 이 스크립트의 메시지로 받는다.
-- 두뇌 스크립트 본문에서 한 번 부른다.
function Core.InstallMessages()
    Combat.InstallMessages(Core.GetAbilitySystem)
    function OnHit(other)
        Core.HandleHit(other)
    end
    -- 메카(C++) 검·검기에 맞았다 (AddMechaHitReceiver). 피해 = damage × 메카 ASC의 AttackPower (Mecha/MechaGAS.lua)
    function OnMechaHit(damage, attacker, direction, position)
        if Core.IsDead() then return false end
        local before = Core.GetHealth()
        local accepted = Combat.ApplyDamage(attacker, obj, damage, direction, position) == true
        -- Presentation result is independent of the existing attack acceptance contract.
        local after = Core.GetHealth()
        local outcome = after < before and (Core.IsDead() and "kill" or "damage") or "none"
        return accepted, outcome
    end
    -- 다른 적·총소리가 보낸 경보 (Core.AlertInRadius)
    function OnAlert(instigator, hops)
        Core.ReceiveAlert(instigator, hops)
    end
end

-- ---------- 상태 조회·변경 ----------

function Core.IsDead() return asc == nil or asc:HasTag("State.Dead") end
function Core.GetHealth() return asc and asc:Get("Health") or 0 end
function Core.GetMaxHealth() return asc and asc:Get("MaxHealth") or 0 end
function Core.GetHealthRatio()
    local max = Core.GetMaxHealth()
    return max > 0 and Core.GetHealth() / max or 0
end
function Core.IsStunned() return asc ~= nil and asc:HasTag("State.Stunned") end
function Core.GetTarget() return target end
function Core.SetInvulnerable(value) if asc then asc:SetLooseTag("State.Invulnerable", value) end end
function Core.IsInvulnerable() return asc ~= nil and asc:HasTag("State.Invulnerable") end
-- 애님 블루프린트에서 이 상태들을 재생(또는 블렌딩)하는 동안은 이동·회전하지 않는다.
-- 공격·피격 클립이 어빌리티(windup+recover)보다 길 때 동작 도중에 플레이어 쪽으로 돌거나 미끄러지는 것을 막는다.
local LOCKING_ANIM_STATES = { "Attack", "Hit", "GetHitF", "Cast", "Rage", "Fire" }

function Core.IsAnimLocked()
    if not cfg or not cfg.animLock then return false end
    local locked = false
    pcall(function()
        local graph = obj:GetAnimGraph()
        if not graph then return end
        for _, name in ipairs(LOCKING_ANIM_STATES) do
            if graph:IsStateActive(name) then locked = true; return end
        end
    end)
    return locked
end

-- 경직·공격 중단 뒤 멈춤·어빌리티 실행 중·공격/피격 애니메이션 재생 중이면 true (두뇌가 이동·새 행동을 쉬는 때)
function Core.IsBusy()
    return asc == nil or asc:HasAnyTags({ "State.Dead", "State.Stunned", "State.Recovering" }) or asc:IsAnyAbilityActive()
        or Core.IsAnimLocked()
end

-- MaxWalkSpeed를 바로 바꾼다. 오래 유지할 속도는 MoveSpeed 어트리뷰트(이펙트)로 바꾸는 편이 낫다
function Core.SetWalkSpeed(speed)
    pcall(function() obj:SetMaxWalkSpeed(speed) end)
end

-- 공격이 끊긴 뒤 seconds초 동안 State.Recovering (두뇌가 쉬는 시간)
function Core.Recover(seconds)
    if asc and seconds and seconds > 0.0 then
        asc:ApplyEffectToSelf(Combat.RecoverEffect, { setByCaller = { Duration = seconds } })
    end
end

-- ---------- 피해·사망 ----------

Die = function(spec)
    local instigator = spec and spec.instigator
    Core.Log("died")
    target = nil
    asc:CancelAllAbilities()
    asc:RemoveAllEffects()
    obj:RemoveTag("Enemy")
    obj:AddTag("Dead")
    pcall(function() obj:SetMechaHitReceiverEnabled(false) end)
    Core.ClearProjectiles()
    pcall(function() obj:StopMovement() end)
    pcall(function() obj:CancelNavigationMove() end)
    -- 쓰러지는 동안 다른 적·플레이어의 길을 막지 않는다 (래그돌이면 캡슐이 꺼지고 래그돌 profile도 캐릭터를 무시한다)
    pcall(function() obj:SetBlocksPawns(false) end)

    Core.Anim("IsDead")
    local ragdoll = false
    if cfg.ragdollOnDeath then
        pcall(function() ragdoll = obj:StartRagdoll() end)
    end
    if not ragdoll then
        Core.PlayMontage(cfg.deathMontage)
    end
    -- StartCorpseDissolve(메카 낙하 미리보기용 홀로그램 디졸브)는 쓰지 않는다: 원래 텍스처가 빠지고 푸른 반투명 실루엣이 된다.
    -- 시체는 사망 파티클과 함께 deathLifeSpan(풀에 든 적은 스포너 CorpseTime) 뒤 사라진다.
    Core.PlaySound(cfg.deathSound, obj.Location, cfg.deathVolume or 1.0,
        RandomRange(cfg.deathSoundPitch, { 0.95, 1.05 }))
    Core.ActivateFx(cfg.deathFx)
    Core.SpawnFx(cfg.deathParticle, obj.Location, nil, cfg.deathParticleLifetime or 2.0)
    Core.Shake(cfg.deathShake)
    Core.HitStop(cfg.deathHitStop)

    if cfg.countKill then
        SetGameValue("EnemyKilled", GetGameValue("EnemyKilled", 0) + 1)
    end
    WriteHealth()
    if onDeath then onDeath(instigator) end
    -- 스포너 풀에 든 적("Pooled" 태그)은 지우지 않는다. 스포너가 시체를 숨겼다가 다시 쓴다
    if not obj:HasTag("Pooled") then
        obj:SetLifeSpan(cfg.deathLifeSpan)
    end
end

-- 경직: GE_Stun을 건다. 슈퍼아머(State.SuperArmor)면 안 걸리고 넉백도 없다.
-- State.Stunned가 붙으면 cancelOnTags에 그 태그가 있는 어빌리티(공격 예고 등)는 저절로 취소된다.
local function Stagger(instigator, direction)
    if not asc:ApplyEffectToSelf(Combat.StunEffect, { setByCaller = { Duration = cfg.hitStun } }) then
        return
    end
    poiseDamage = 0.0
    if cfg.knockback > 0.0 then
        local push = direction
        if not push and instigator and instigator:IsValid() then
            push = obj.Location - instigator.Location
        end
        if push then
            push = Horizontal(push):Normalize()
            if push:Length() > 0.0 then
                pcall(function() obj:Launch((push + FVector(0, 0, 0.25)):Normalize(), cfg.knockback) end)
            end
        end
    end
    Core.Anim("IsHit")
    Core.PlayMontage(cfg.hitMontage)
    if onStagger then onStagger() end
end

-- ASC의 Damaged 이벤트 (GE_Damage가 들어온 뒤). 죽는 타격이면 이어서 Died가 온다.
OnDamaged = function(amount, spec)
    local instigator = spec.instigator
    local direction = spec.context and spec.context.direction
    Core.Log(string.format("took %s damage, hp %s/%s", tostring(amount), tostring(asc:Get("Health")),
        tostring(asc:Get("MaxHealth"))))
    if instigator and instigator:IsValid() and instigator:HasTag(cfg.targetTag) then
        -- 맞으면 멀리서 쏜 대상이라도 aggroTime 동안 위치를 알고 쫓고, 주변 적에게도 알린다
        Core.Aggro(instigator, cfg.aggroTime)
        Core.AlertNearby(instigator, 1)
    end
    if cfg.hitParticle then
        -- 맞은 자리에서 때린 쪽으로 튀도록 방향을 뒤집는다 (죽는 타격에도 띄운다)
        -- 때린 쪽은 공격자 위치로 정한다. 메카 검의 direction은 칼날(손잡이→끝) 방향이라 뒤집히거나 옆을 향할 수 있다.
        -- 공격자가 없을 때(C++ 총알)만 날아온 방향을 뒤집어 쓴다.
        local facing = nil
        if instigator and instigator:IsValid() and instigator ~= obj then
            local toward = Horizontal(instigator.Location - obj.Location)
            if toward:Length() > 0.01 then facing = toward:Normalize() end
        end
        if not facing and direction and direction:Length() > 0.001 then
            facing = direction:Normalize() * -1.0
        end
        local at = (spec.context and spec.context.hitPoint) or (obj.Location + FVector(0, 0, 0.3))
        if facing then
            at = at + facing * (cfg.hitParticleOffset or 0.0)
            -- 몸 중심에서 때린 쪽으로 캡슐 반지름 + 0.15m보다 안쪽이면 그만큼 더 꺼낸다
            local radius = 0.0
            pcall(function() radius = obj:GetCapsuleRadius() end)
            local side = Horizontal(facing)
            if radius > 0.0 and side:Length() > 0.01 then
                side = side:Normalize()
                local front = Horizontal(at - obj.Location):Dot(side)
                local need = radius + 0.15
                if front < need then
                    at = at + side * (need - front)
                end
            end
        end
        Core.SpawnFx(cfg.hitParticle, at, facing, 1.5)
        -- 덧붙이는 파티클 (보스처럼 맞을 때 더 화려해야 하는 적)
        for _, extra in ipairs(cfg.hitParticleExtra or {}) do
            Core.SpawnFx(extra, at, facing, 1.5)
        end
    end
    -- 타격감: 짧은 히트스톱. 연사로 계속 멈추지 않도록 hitHitStopCooldown마다 한 번만
    if cfg.hitHitStop and cfg.hitHitStop > 0.0 and feelClock >= nextHitStopAt then
        nextHitStopAt = feelClock + (cfg.hitHitStopCooldown or 0.2)
        local big = cfg.hitHitStopBigDamage and amount >= cfg.hitHitStopBigDamage
        Core.HitStop(big and cfg.hitHitStop * 2.0 or cfg.hitHitStop, cfg.hitHitStopDilation or 0.08)
    end
    if asc:Get("Health") <= 0 then return end

    poiseDamage = poiseDamage + amount
    poiseTimer = cfg.poiseResetTime
    if poiseDamage > asc:Get("Poise") then
        Stagger(instigator, direction)
    end
    if onDamaged then onDamaged(amount, instigator, direction) end
end

-- 이 적이 피해를 받는다 (GE_Damage). 들어가면 true, 죽었거나 무적이면 nil.
function Core.ApplyDamage(amount, instigator, direction)
    return Combat.ApplyDamage(instigator, obj, amount, direction) or nil
end

-- 바닥 원 안(수평 거리 radius, 높이 차 height 이내)의 tag 액터 목록. 바닥 예고 데칼과 판정이 일치한다.
Core.DEFAULT_HEIGHT = 3.0
-- 피격 판정은 대상의 몸(캡슐)까지 본다. 기준 몸(FPS 플레이어: 반지름 0.5, 절반 높이 1.0)보다 큰 만큼
-- 판정이 넓어진다 → 플레이어 판정은 예전과 같고, 메카(0.85 / 2.0)처럼 큰 몸은 몸 가장자리·다리에 닿아도 맞는다.
local BODY_RADIUS, BODY_HALF_HEIGHT = 0.5, 1.0
local bodyExtra = {}   -- UUID → { 반지름 추가, 높이 추가 }

local function BodyExtra(actor)
    if actor:HasTag("MechaBarrier") then
        local _, radius = actor:GetMechaBarrierGeometry()
        return math.max(0, radius - BODY_RADIUS), math.max(0, radius - BODY_HALF_HEIGHT)
    end
    local cached = bodyExtra[actor.UUID]
    if cached then return cached[1], cached[2] end
    local radius, halfHeight = BODY_RADIUS, BODY_HALF_HEIGHT
    pcall(function() radius = actor:GetCapsuleRadius() end)
    pcall(function() halfHeight = actor:GetCapsuleHalfHeight() end)
    if radius <= 0 then radius = BODY_RADIUS end
    cached = { math.max(0.0, radius - BODY_RADIUS), math.max(0.0, halfHeight - BODY_HALF_HEIGHT) }
    bodyExtra[actor.UUID] = cached
    return cached[1], cached[2]
end
Core.BodyExtra = BodyExtra

function Core.FindInCylinder(center, radius, tag, height, includeBarriers)
    height = height or Core.DEFAULT_HEIGHT
    local result = {}
    for _, actor in ipairs(FindActorsInRadius(center, radius + height + 2.0, tag)) do
        local offset = actor.Location - center
        local extraRadius, extraHeight = BodyExtra(actor)
        if Horizontal(offset):Length() <= radius + extraRadius and math.abs(offset.z) <= height + extraHeight then
            result[#result + 1] = actor
        end
    end
    -- A shield is an attackable surface, even when the robot is beyond melee range.
    -- Replace protected bodies so one area hit cannot damage both body and shield.
    if includeBarriers or tag == cfg.targetTag then
        local fields, blocked = {}, {}
        for _, field in ipairs(GetActorsWithTag("MechaBarrier")) do
            local owner = field:GetMechaBarrierOwner()
            if owner and owner:IsValid() and owner:HasTag(tag) then
                local protecting = obj:GetProtectingMechaBarrier(owner)
                if protecting and protecting:IsValid() and protecting.UUID == field.UUID
                    and field:OverlapsMechaBarrierAttack(center, radius, height) then
                    fields[#fields + 1] = field
                    blocked[owner.UUID] = true
                end
            end
        end
        local filtered = {}
        for _, actor in ipairs(result) do if not blocked[actor.UUID] then filtered[#filtered + 1] = actor end end
        for _, field in ipairs(fields) do filtered[#filtered + 1] = field end
        return filtered
    end
    return result
end

-- 바닥 원 안의 tag 액터 모두에게 피해(GE_Damage)를 준다. 피해를 받은 액터 목록을 돌려준다.
-- 적·플레이어 어느 스크립트에서나 쓸 수 있다.
function Core.DamageInRadius(center, radius, tag, amount, instigator, height, includeBarriers)
    local hit = {}
    for _, actor in ipairs(Core.FindInCylinder(center, radius, tag, height, includeBarriers)) do
        if actor:IsValid() and (not instigator or actor.UUID ~= instigator.UUID) then
            local direction = Horizontal(actor.Location - center)
            if Combat.ApplyDamage(instigator, actor, amount, direction) then
                hit[#hit + 1] = actor
            end
        end
    end
    return hit
end

-- 보스 강공격에 맞은 메카를 seconds초 기절시킨다 (Combat.StunEffect → State.Stunned).
-- 메카 ASC(Mecha/MechaGAS.lua)만 mechaStaggerable = true라 다른 대상(맨몸 플레이어·적)은 그대로 둔다.
-- 기절이 끝난 메카는 잠시 State.SuperArmor라 연달아 묶이지 않는다. 피해가 들어간 대상에만 부른다
function Core.StunMecha(target, seconds)
    if not target or not target:IsValid() or not seconds or seconds <= 0 then return false end
    local targetAsc = AbilitySystem.Find(target)
    if not targetAsc or not targetAsc.mechaStaggerable or targetAsc:HasTag("State.Dead") then return false end
    return targetAsc:ApplyEffectToSelf(Combat.StunEffect, { setByCaller = { Duration = seconds } }) ~= nil
end

-- 플레이어의 기존 C++ 총알(ProjectileActor)은 Lua 적을 모르므로, 물리 충돌(OnHit)로 들어온 총알을 피해로 바꾼다.
-- 각 적의 OnHit(other)에서 부른다. 같은 총알은 풀에서 재사용되므로 짧은 간격으로만 중복을 막는다.
local recentHits = {}
local BULLET_DAMAGE = 1
local BULLET_HIT_INTERVAL = 0.25

local function IsBullet(actor)
    return actor:HasComponent("UProjectileMovementComponent") or actor:HasComponent("ProjectileMovementComponent")
end

function Core.HandleHit(other)
    if Core.IsDead() or not other or not other:IsValid() or not IsBullet(other) then return end
    local now = GetTime()
    local last = recentHits[other.UUID]
    if last and now - last < BULLET_HIT_INTERVAL then return end
    recentHits[other.UUID] = now
    Core.ApplyDamage(BULLET_DAMAGE, nil, other.Velocity)
end

-- ---------- 지면 발사체 ----------
-- 바닥을 미끄러지는 데칼 구체. 발사체를 가진 스크립트가 움직이고 판정한다.
-- spec = { from, direction, speed, radius, damage, lifetime, color, texture }
--   벽·지형(Weapon 채널)에 막히면 그 자리에서 터진다. passWalls = true면 벽을 뚫고 간다 (지면 충격파 같은 것)
--   decal = false면 바닥 데칼 없이 움직인다. 이때는 burst(파티클 경로)를 burstInterval초마다 지나가는 자리에 터뜨려 보이게 한다
function Core.FireGroundProjectile(spec)
    local direction = Horizontal(spec.direction):Normalize()
    if direction:Length() <= 0.0 then return end
    local position = spec.from
    if spec.aimPoint then
        position = FVector(spec.from.x, spec.from.y, GroundAt(spec.from).z + (spec.trailHeight or 0.8))
        local delta = spec.aimPoint - position
        local horizontal = Horizontal(delta):Length()
        direction = horizontal > 0.01 and FVector(direction.x, direction.y, delta.z / horizontal):Normalize()
            or delta:Normalize()
    end
    local lifetime = spec.lifetime or 3.0
    local radius = spec.radius or 0.6
    local decal = nil
    if spec.decal ~= false then
        decal = Core.SpawnGroundDecal(spec.from, radius, lifetime + 0.2, spec.color or Core.COLOR_BOLT,
            spec.texture or Core.ORB_TEXTURE, { 0.0, 0.05, lifetime + 0.2, 0.0 })
        if not decal then return end
    end
    projectiles[#projectiles + 1] = {
        decal = decal,
        position = position,
        airborne = spec.aimPoint ~= nil,
        burst = spec.burst,
        burstInterval = spec.burstInterval or 0.1,
        burstTimer = 0.0,
        direction = direction,
        speed = spec.speed or 8.0,
        radius = radius,
        damage = spec.damage or 1,
        targetTag = spec.targetTag or cfg.targetTag,
        remaining = lifetime,
        groundTimer = 0.0,
        groundZ = GroundAt(spec.from).z,
        -- 선택: 따라다니는 궤적 파티클(trail)과 맞았을 때 파티클(impact). trailHeight는 바닥에서의 높이
        trail = Core.SpawnFx(spec.trail, spec.from, direction, lifetime + 0.8),
        trailHeight = spec.trailHeight or 0.8,
        impact = spec.impact,
        passWalls = spec.passWalls == true,
    }
end

-- 이번 프레임에 탄이 지나간 구간(start → probe)에 벽이 있나. 같은 편(Enemy 태그)은 지나간다.
-- 대상이 맞으면 "target", 벽이면 "wall"과 맞은 자리, 없으면 nil
local function TraceProjectileStep(start, probe)
    local segment = probe - start
    local length = segment:Length()
    if length <= 0.001 then return nil end
    local hit = nil
    pcall(function() hit = WeaponTrace(start, segment * (1.0 / length), length) end)
    if not hit then return nil end
    local actor = hit.Actor
    if actor and actor:IsValid() then
        if actor:HasTag(cfg.targetTag) then return "target", hit.Position, actor end
        if actor:HasTag("Enemy") then return nil end
    end
    return "wall", hit.Position
end

function Core.ClearProjectiles()
    for _, p in ipairs(projectiles) do
        if p.decal and p.decal:IsValid() then p.decal:Destroy() end
        if p.trail and p.trail:IsValid() then p.trail:Destroy() end
    end
    projectiles = {}
end

function Core.TickProjectiles(dt)
    for i = #projectiles, 1, -1 do
        local p = projectiles[i]
        local start = p.airborne and p.position or FVector(p.position.x, p.position.y, p.groundZ + 1.0)
        p.remaining = p.remaining - dt
        p.position = p.position + p.direction * (p.speed * dt)
        -- 바닥 높이는 가끔만 다시 잰다
        p.groundTimer = p.groundTimer - dt
        if p.groundTimer <= 0.0 then
            p.groundTimer = 0.1
            p.groundZ = GroundAt(p.position).z
        end
        local alive = p.remaining > 0.0 and (not p.decal or p.decal:IsValid())
        if alive then
            if p.decal then p.decal.Location = FVector(p.position.x, p.position.y, p.groundZ + 0.5) end
            if p.burst then
                p.burstTimer = p.burstTimer - dt
                if p.burstTimer <= 0.0 then
                    p.burstTimer = p.burstInterval
                    Core.SpawnFx(p.burst, FVector(p.position.x, p.position.y, p.groundZ + 0.2), p.direction, 1.2)
                end
            end
            if p.trail and p.trail:IsValid() then
                p.trail.Location = p.airborne and p.position or FVector(p.position.x, p.position.y, p.groundZ + p.trailHeight)
            end
            local probe = p.airborne and p.position or FVector(p.position.x, p.position.y, p.groundZ + 1.0)
            local field, contact = obj:TraceMechaBarrier(start, probe)
            if field and field:IsValid() then
                Combat.ApplyDamage(obj, field, p.damage, p.direction, contact)
                alive = false
                Core.SpawnFx(p.impact, contact, p.direction, 1.5)
            elseif #Core.DamageInRadius(probe, p.radius + 0.3, p.targetTag, p.damage, obj, p.airborne and p.radius or 2.0, true) > 0 then
                alive = false
                Core.SpawnFx(p.impact, FVector(p.position.x, p.position.y, p.groundZ + p.trailHeight), p.direction, 1.5)
            elseif not p.passWalls then
                -- 벽을 뚫고 가지 않게: 이번 프레임에 지나간 구간에 막힌 것이 있으면 거기서 터진다
                local kind, point, actor = TraceProjectileStep(start, probe)
                if kind == "target" then
                    Combat.ApplyDamage(obj, actor, p.damage, p.direction)
                end
                if kind then
                    alive = false
                    Core.SpawnFx(p.impact, point, p.direction, 1.5)
                end
            end
        end
        -- 피격·수명 종료 시 탄과 궤적을 함께 제거한다.
        if not alive then
            if p.decal and p.decal:IsValid() then p.decal:Destroy() end
            if p.trail and p.trail:IsValid() then p.trail:Destroy() end
            table.remove(projectiles, i)
        end
    end
    return #projectiles > 0
end

-- ---------- 대상 탐색·이동 ----------

-- 살아 있는 가장 가까운 대상을 고른다. chaseForever(기본)면 찾은 대상은 죽을 때까지 놓지 않는다.
-- chaseForever = false면 쫓던 대상은 loseRadius까지 유지한다.
-- 어그로 중(맞았거나 경보를 받은 뒤 aggroTime)에는 loseRadius 대신 aggroLoseRadius까지 쫓고, 안 보여도 포기하지 않는다.
local function UpdatePlayerTarget(dt)
    if Core.IsDead() then return nil end
    if cfg.passive then return nil end -- 튜토리얼 표적: 대상을 잡지 않고 제자리에 서 있는다
    retargetTimer = retargetTimer - dt
    local aggro = Core.IsAggro()
    local loseRadius = aggro and math.max(cfg.loseRadius, cfg.aggroLoseRadius or 0.0) or cfg.loseRadius
    if target and (not IsAlive(target) or (not cfg.chaseForever and Core.DistanceTo(target) > loseRadius)) then
        target = nil
        aggroUntil = -1000.0
    end
    if not target and obj:HasTag("Hunt") then
        -- 스포너가 bHuntPlayer로 만든 적(점령 뒤 몰려오는 적 등): 찾을 필요 없이 처음부터 플레이어를 쫓는다
        local player = nil
        pcall(function() player = GetPlayerPawn() end)
        if player and IsAlive(player) then
            target = player
            Core.NoteSeen(player)
        end
    end
    if target and cfg.chaseForever then
        -- 끝까지 쫓는다: 거리·시야로 놓치지 않는다 (보이면 마지막으로 본 곳만 갱신)
        if cfg.requireSight and Core.CanSee(target) then Core.NoteSeen(target) end
        return target
    end
    if target and cfg.requireSight then
        -- 시야에서 사라지면 memoryTime 동안 마지막으로 본 곳으로 간다. 그 뒤로도 못 보면 포기한다
        if Core.CanSee(target) then
            Core.NoteSeen(target)
        elseif not aggro and GetTime() - lastSeenTime > cfg.memoryTime then
            target = nil
        end
    end
    if target or retargetTimer > 0.0 then return target end

    retargetTimer = cfg.retargetInterval
    -- 플레이어가 이 적을 발견하면(화면 안 + 카메라에서 가려지지 않음) 이 적도 플레이어를 알아챈다.
    -- 주변 적에게 경보는 퍼뜨리지 않는다: 화면에 들어온 적만 하나씩 반응한다.
    local spotter = Core.SpottedByPlayer()
    if spotter then
        target = spotter
        Core.NoteSeen(spotter)
        return target
    end
    for _, actor in ipairs(FindActorsInRadius(obj.Location, cfg.detectionRadius, cfg.targetTag)) do
        if actor.UUID ~= obj.UUID and IsAlive(actor) then
            if not cfg.requireSight or Core.DistanceTo(actor) <= cfg.closeSenseRadius or Core.CanSee(actor) then
                target = actor
                Core.NoteSeen(actor)
                Core.AlertNearby(actor, 1) -- 찾았으면 주변 적에게도 알린다
                break
            end
        end
    end
    return target
end

-- 조종 중인 플레이어 폰의 카메라 화면에 이 적이 보이면 그 폰을, 아니면 nil.
-- ProjectObjectiveToScreen이 화면 안인지와 카메라→적 Visibility 레이(벽에 가려졌는지)를 함께 본다.
-- 적 캡슐·메시는 Visibility를 무시하므로 다른 적 뒤에 있어도 가려진 것으로 치지 않는다.
function Core.SpottedByPlayer()
    if not cfg.noticeWhenSeen then return nil end
    local player = nil
    pcall(function() player = GetPlayerPawn() end)
    if not player or not IsAlive(player) or not player:HasTag(cfg.targetTag) then return nil end
    if Core.DistanceTo(player) > (cfg.noticeWhenSeenRadius or 100.0) then return nil end
    -- 화면 투영의 visible은 카메라에서 쏜 레이가 막히면 false다 (손에 든 무기·다른 적·메시에 자주 막힌다)
    local x, y, visible = nil, nil, false
    pcall(function() x, y, visible = ProjectObjectiveToScreen(obj.Location + FVector(0, 0, cfg.eyeHeight or 0.6)) end)
    if not x then return nil end
    if visible then return player end
    -- 화면 범위 안인데 카메라 레이가 무기·다른 물체에 막혔을 수 있다: 플레이어가 이쪽을 보고 있고 벽이 없으면 본 것으로 친다
    if math.abs(x) <= 1.0 and math.abs(y or 0) <= 1.0 then
        local toMe = Horizontal(obj.Location - player.Location)
        local forward = Horizontal(player:GetForwardVector())
        if toMe:Length() > 0.01 and forward:Length() > 0.01
            and toMe:Normalize():Dot(forward:Normalize()) > 0.5 and Core.CanSee(player) then
            return player
        end
    end
    return nil
end

-- ---------- 어그로·경보 ----------
function Core.BarrierFor(actor)
    if not actor or not actor:IsValid() then return nil end
    if actor:HasTag("MechaBarrier") then return Combat.IsAlive(actor) and actor or nil end
    local field = obj:GetProtectingMechaBarrier(actor)
    return field and field:IsValid() and field or nil
end

function Core.UpdateTarget(dt)
    local player = UpdatePlayerTarget(dt)
    return Core.BarrierFor(player) or player
end

-- Core.Aggro(actor, seconds)        : actor를 대상으로 삼고 seconds 동안 위치를 안다
-- Core.IsAggro()                    : 어그로 중인지
-- Core.AlertNearby(actor, hops)     : 이 적 주변(alertRadius)의 다른 적에게 OnAlert를 보낸다 (2초에 한 번)
-- Core.AlertInRadius(center, radius, instigator, hops) : 어느 스크립트에서나. 총소리 등 (플레이어 FPSCharacter가 쓴다)
-- 받은 적은 어그로가 되고, hops가 남았으면 한 번 더 주변에 퍼뜨린다 (뭉친 무리가 한꺼번에 반응)

function Core.IsAggro()
    return GetTime() < aggroUntil
end

function Core.Aggro(actor, seconds)
    if Core.IsDead() or not actor or not actor:IsValid() then return end
    target = actor
    Core.NoteSeen(actor)
    aggroUntil = math.max(aggroUntil, GetTime() + (seconds or cfg.aggroTime or 0.0))
end

function Core.AlertInRadius(center, radius, instigator, hops)
    if not radius or radius <= 0.0 or not instigator or not instigator:IsValid() then return end
    for _, other in ipairs(FindActorsInRadius(center, radius, "Enemy")) do
        if other.UUID ~= instigator.UUID and (not obj or other.UUID ~= obj.UUID) then
            pcall(function() other:SendMessage("OnAlert", instigator, hops or 0) end)
        end
    end
end

function Core.AlertNearby(actor, hops)
    local now = GetTime()
    if now < nextAlertTime then return end
    nextAlertTime = now + 2.0
    Core.AlertInRadius(obj.Location, cfg.alertRadius or 0.0, actor, hops)
end

function Core.ReceiveAlert(instigator, hops)
    if cfg.ignoreAlerts or Core.IsDead() or not instigator or not instigator:IsValid() then return end
    if not instigator:HasTag(cfg.targetTag) or not IsAlive(instigator) then return end
    local hadTarget = target ~= nil
    Core.Aggro(instigator, cfg.aggroTime)
    if not hadTarget and (hops or 0) > 0 then
        Core.AlertNearby(instigator, hops - 1)
    end
end

-- 대상을 어디로 쫓을지: 보이거나 어그로 중이면 지금 위치, 아니면 마지막으로 본 곳
function Core.ChaseGoal(actor)
    local field = Core.BarrierFor(actor)
    if field then local _, _, point = field:GetMechaBarrierContact(obj, 0.15); return point end
    if cfg.chaseForever or Core.CanSee(actor) or Core.IsAggro() then return actor.Location end
    return lastSeenLocation or actor.Location
end

function Core.DistanceTo(actor)
    local field = Core.BarrierFor(actor)
    if field then
        local _, gap = field:GetMechaBarrierContact(obj, 0.15)
        return gap + math.min(0.5, obj:GetCapsuleRadius())
    end
    return Horizontal(actor.Location - obj.Location):Length()
end

function Core.DirectionTo(location)
    return Horizontal(location - obj.Location):Normalize()
end

-- location 쪽으로 몸을 돌린다. 한 번에 꺾지 않고 cfg.turnRate(도/초)로 돈다: 0.15초마다 바뀌는 조향 방향에
-- 몸이 순간이동하듯 툭툭 꺾이면 걷는 모습이 끊겨 보인다. instant=true면 바로 돌린다
function Core.FaceLocation(location, instant)
    local d = Horizontal(location - obj.Location)
    if d:Length() < 0.001 then return end
    local want = math.deg(atan2(d.y, d.x))
    local rate = cfg and cfg.turnRate or 0.0
    if not instant and rate > 0.0 then
        local current = obj.Rotation.yaw
        local delta = (want - current + 180.0) % 360.0 - 180.0
        local step = rate * frameDt
        if math.abs(delta) > step then
            want = current + (delta > 0.0 and step or -step)
        end
    end
    obj.Rotation = FRotator(0.0, want, 0.0)
end

function Core.FaceDirection(direction, instant)
    Core.FaceLocation(obj.Location + direction, instant)
end

function Core.MoveToward(location, scale)
    local d = Horizontal(location - obj.Location)
    if d:Length() < 0.001 then return end
    Core.FaceLocation(location)
    obj:AddMovementInput(d:Normalize(), scale or 1.0)
end

-- 바라보는 방향은 그대로 두고 direction으로 움직인다 (뒷걸음질·옆걸음)
function Core.MoveInDirection(direction, scale)
    local d = Horizontal(direction)
    if d:Length() < 0.001 then return end
    obj:AddMovementInput(d:Normalize(), scale or 1.0)
end

function Core.Stop()
    if navMoving then
        navMoving = false
        navGoal = nil
        pcall(function() obj:CancelNavigationMove() end)
    end
    pcall(function()
        if obj:IsOnGround() then obj:StopMovement() end
    end)
end

-- ---------- 인지·이동 (일반 적 두뇌용) ----------
-- Core.CanSee(actor)        : 눈높이에서 대상까지 벽에 막히지 않았는지 (0.2초 캐시)
-- Core.ChaseTo(location)    : 내비메시가 있으면 경로 이동, 없으면 벽을 피해 조향 + 다른 적과 간격 유지 + 끼임 탈출
-- Core.SeparationVector()   : 가까운 다른 적에게서 멀어지는 방향 (0.3초마다 갱신)
-- Core.LastSeenLocation()   : 대상을 마지막으로 본 곳


function Core.ResetMovement()
    navState = "unknown"
    navRepathTimer = 0.0
    navGoal = nil
    navMoving = false
    navFailStatus = nil
    sightCache = {}
    lastSeenLocation = nil
    lastSeenTime = -1000.0
    steerTimer = 0.0
    steerDirection = nil
    separation = FVector(0, 0, 0)
    separationGoal = FVector(0, 0, 0)
    separationTimer = 0.0
    stuckTimer = 0.0
    stuckCheckLocation = nil
    unstickTimer = 0.0
    unstickDirection = nil
    aggroUntil = -1000.0
    nextAlertTime = 0.0
    navProgressTimer = 0.0
    navProgressLocation = nil
    navBlockedTimer = 0.0
end

function Core.NoteSeen(actor)
    if actor and actor:IsValid() then
        lastSeenLocation = actor.Location
        lastSeenTime = GetTime()
    end
end

function Core.LastSeenLocation() return lastSeenLocation end

-- origin에서 direction으로 distance 안에 벽(Visibility 채널)이 있으면 그 거리를, 없으면 nil
local function WallDistance(origin, direction, distance)
    local hit = nil
    pcall(function() hit = Raycast(origin, direction) end)
    if not hit then return nil end
    local d = (hit - origin):Length()
    if d <= distance then return d end
    return nil
end

function Core.CanSee(actor)
    if not actor or not actor:IsValid() then return false end
    local now = GetTime()
    local cached = sightCache[actor.UUID]
    if cached and now - cached[1] < 0.2 then return cached[2] end

    local eye = obj.Location + FVector(0, 0, cfg.eyeHeight or 0.6)
    local goal = actor.Location + FVector(0, 0, 0.5)
    if actor:HasTag("MechaBarrier") then goal = actor:GetMechaBarrierContact(obj, 0.15) end
    local toGoal = goal - eye
    local distance = toGoal:Length()
    local visible = true
    if distance > 0.5 then
        -- 대상 캡슐에 맞는 경우를 위해 1m 여유를 둔다
        local wall = WallDistance(eye, toGoal * (1.0 / distance), distance)
        visible = (wall == nil) or (wall >= distance - 1.0)
    end
    sightCache[actor.UUID] = { now, visible }
    return visible
end

function Core.SeparationVector()
    return separation
end

-- 분리 힘이 0.15초마다 계단식으로 바뀌면 이동 방향이 툭툭 꺾인다: 목표값만 0.15초마다 구하고 실제 값은 매 프레임 따라간다
local function UpdateSeparation(dt)
    separation = separation + (separationGoal - separation) * math.min(1.0, (dt or 0.016) * 8.0)
    separationTimer = separationTimer - dt
    if separationTimer > 0.0 then return end
    separationTimer = 0.15
    local push = FVector(0, 0, 0)
    local radius = cfg.separationRadius or 0.0
    if radius > 0.0 then
        for _, other in ipairs(FindActorsInRadius(obj.Location, radius, "Enemy")) do
            if other.UUID ~= obj.UUID then
                local away = Horizontal(obj.Location - other.Location)
                local d = away:Length()
                if d < 0.01 then
                    away = FVector(math.cos(obj.UUID), math.sin(obj.UUID), 0.0)
                    d = 0.01
                end
                push = push + away * ((radius - math.min(d, radius)) / radius / d)
            end
        end
    end
    separationGoal = push
end

local function Rotate2D(v, degrees)
    local r = math.rad(degrees)
    local c, s = math.cos(r), math.sin(r)
    return FVector(v.x * c - v.y * s, v.x * s + v.y * c, 0.0)
end
Core.Rotate2D = Rotate2D

-- 이동과 같은 캡슐/충돌 필터로 몸 전체가 지나갈 수 있는지 확인한다.
local function MovementBlocked(direction)
    local probe = math.max(0.12, math.min(0.6, (cfg.walkSpeed or 400.0) * 0.001))
    local normal = obj:ProbeMovementObstacle(direction, probe)
    return normal ~= nil and direction:Normalize():Dot(normal) < -0.001, normal
end

local function ClearDirection(direction)
    local dir = direction:Normalize()
    for _ = 1, 2 do
        local blocked, normal = MovementBlocked(dir)
        if not blocked then return dir end
        dir = Horizontal(dir - normal * dir:Dot(normal))
        if dir:Length() < 0.01 then return nil end
        dir = dir:Normalize()
    end
    if not MovementBlocked(dir) then return dir end
    return nil
end

-- 분리 힘까지 합친 최종 방향으로 조향한다. 캐시한 방향도 매 프레임 안전성을 확인한다.
local function SteerAround(desired, dt)
    steerTimer = steerTimer - dt
    if steerTimer > 0.0 then
        if not steerDirection then return nil end -- 갇힌 무리는 모든 방향을 매 프레임 다시 조사하지 않는다.
        if not MovementBlocked(steerDirection) then return steerDirection end
    end
    steerTimer = 0.15
    local best = nil
    local side = (obj.UUID % 2 == 0) and 1 or -1
    for _, angle in ipairs({ 0, 30, -30, 60, -60, 90, -90, 130, -130, 180 }) do
        angle = angle * side
        local dir = ClearDirection(Rotate2D(desired, angle))
        if dir then
            best = dir
            break
        end
    end
    steerDirection = best -- 빈 방향이 없으면 멈춘다. 검사하지 않은 후진 방향을 쓰지 않는다.
    return steerDirection
end

Core.WallDistance = WallDistance

-- 밀집 상태에서도 탈출을 시도하되, 실제로 빈 방향만 0.8초 동안 유지한다.
local function UpdateStuck(desired, dt)
    if unstickTimer > 0.0 then
        unstickTimer = unstickTimer - dt
        if unstickDirection and not MovementBlocked(unstickDirection) then return unstickDirection end
        unstickTimer, unstickDirection = 0.0, nil
    end
    if not stuckCheckLocation then stuckCheckLocation = obj.Location end
    stuckTimer = stuckTimer + dt
    if stuckTimer < 1.0 then return nil end
    local moved = stuckCheckLocation and Horizontal(obj.Location - stuckCheckLocation):Length() or 99.0
    stuckTimer = 0.0
    stuckCheckLocation = obj.Location
    if moved < 0.3 then
        local side = (obj.UUID % 2 == 0) and 1 or -1
        for _, angle in ipairs({ 90, -90, 130, -130, 180 }) do
            local dir = ClearDirection(Rotate2D(desired, angle * side))
            if dir then
                unstickDirection, unstickTimer = dir, 0.8
                return dir
            end
        end
    end
    return nil
end

local function NavigateTo(location, dt)
    if not cfg.useNavigation or navState == "none" then return false end
    if navMoving then
        if obj:IsNavigationBlocked() then
            navMoving, navGoal = false, nil
            navBlockedTimer = 1.0
            return false
        end
        if not obj:IsNavigationMoving() then navMoving = false end
    end
    navRepathTimer = navRepathTimer - dt
    if navMoving and navRepathTimer > 0.0 then return true end
    -- 엔진의 0.75초 막힘 판정을 재요청으로 지우지 않는다. 움직이는 대상도 최대 1초마다 갱신한다.
    navRepathTimer = 1.0
    -- 내비 목표는 바닥이어야 한다: 내비메시는 목표점을 위아래로 MaxStepHeight + 2셀(Zombie 0.2m)까지만 찾는다.
    -- 대상의 Location은 캡슐 중심(바닥에서 약 1m 위)이라 그대로 넘기면 GoalProjectionFailed가 난다.
    -- RaycastGround는 정적 지형만 맞으므로 대상 캡슐 안에서 쏴도 된다
    local goal = location
    pcall(function()
        local hit = RaycastGround(location + FVector(0, 0, 0.3), FVector(0, 0, -1), 6.0)
        if hit then goal = hit.Position end
    end)
    local status = nil
    pcall(function() status = obj:MoveToLocation(goal) end)
    -- PartialPath는 엔진이 경로를 만들지 않는다 (RequestMoveTo는 Success일 때만 따라간다): 실패로 보고 조향한다
    if status == NavPathStatus.Success then
        if navState ~= "ok" then Core.Log("navigation ok (path following)") end
        navState = "ok"
        navGoal = location
        navMoving = true
        navFailStatus = nil
        return true
    end
    if status ~= navFailStatus then
        navFailStatus = status
        Core.Log("navigation failed: " .. tostring(status) .. " goal " .. tostring(goal) .. ", steering instead")
    end
    if status == NavPathStatus.NoNavMesh or status == NavPathStatus.PresetNotBuilt
        or status == NavPathStatus.NoCompatiblePreset or status == NavPathStatus.PresetNotFound then
        navState = "none" -- 이 맵에는 내비메시가 없다: 다시 묻지 않고 조향으로 간다
        Core.Log("no usable navmesh (" .. tostring(status) .. "), steering instead")
    end
    navMoving = false
    return false
end

local function CancelNav()
    if navMoving then
        navMoving = false
        navGoal = nil
        pcall(function() obj:CancelNavigationMove() end)
    end
end
Core.CancelNavigation = CancelNav

-- location 쪽으로 쫓아간다. direct=true면 (보이고 가까울 때) 경로 없이 바로 다가간다.
-- 내비 경로를 따라가면 true, 조향(경로 없음·실패)이면 false를 돌려준다
function Core.ChaseTo(location, dt, direct, scale)
    local field = Core.BarrierFor(target)
    if field and field:OverlapsMechaBarrierAttack(location, 0, 0) then
        local _, _, point = field:GetMechaBarrierContact(obj, 0.15)
        location = point
    end
    dt = dt or 0.016
    UpdateSeparation(dt)
    local desired = Horizontal(location - obj.Location)
    local distance = desired:Length()
    if distance < 0.05 then Core.Stop(); return false end
    desired = desired * (1.0 / distance)

    if navBlockedTimer > 0.0 then navBlockedTimer = navBlockedTimer - dt end
    if not direct and navBlockedTimer <= 0.0 and NavigateTo(location, dt) then
        -- 경로 이동이 몸을 돌리고 움직인다. 1.5초 동안 거의 못 움직였으면 (다른 적·소품에 막힘) 잠시 조향으로 빠져나온다
        if not navProgressLocation then navProgressLocation = obj.Location end
        navProgressTimer = navProgressTimer + dt
        if navProgressTimer >= 1.5 then
            local moved = navProgressLocation and Horizontal(obj.Location - navProgressLocation):Length() or 99.0
            navProgressTimer = 0.0
            navProgressLocation = obj.Location
            if moved < 0.4 then
                navBlockedTimer = 1.0
                CancelNav()
            end
        end
        -- 경로 방향(엔진이 같은 입력 벡터에 더한다)에 아군 분리 힘을 얹는다: 같은 길로 오는 적끼리 겹치지 않고 옆으로 벌어진다
        if navMoving then
            local sep = separation
            local sepLength = sep:Length()
            if sepLength > 0.01 then
                if sepLength > 1.0 then sep = sep * (1.0 / sepLength) end
                obj:AddMovementInput(sep, cfg.separationWeight or 0.7)
            end
            return true
        end
    end
    navProgressTimer = 0.0
    navProgressLocation = nil
    CancelNav()

    local combined = Horizontal(desired + separation * 0.8)
    if combined:Length() < 0.01 then combined = desired end
    combined = combined:Normalize()
    local dir = UpdateStuck(combined, dt) or SteerAround(combined, dt)
    if not dir then Core.Stop(); return false end
    Core.FaceDirection(dir)
    obj:AddMovementInput(dir, scale or 1.0)
    return false
end

-- 바라보는 방향은 유지한 채 direction으로 움직이되 벽은 피한다 (옆걸음·뒷걸음)
function Core.StrafeTo(direction, dt, scale)
    UpdateSeparation(dt or 0.016)
    CancelNav()
    local d = Horizontal(direction)
    if d:Length() < 0.001 then return false end
    d = d:Normalize()
    d = Horizontal(d + separation * 0.6)
    if d:Length() < 0.01 then return false end
    if MovementBlocked(d) then Core.Stop(); return false end
    obj:AddMovementInput(d:Normalize(), scale or 1.0)
    return true
end

-- ASC(이펙트 시간·어빌리티)·경직 저항·발사체를 갱신한다. 각 적의 Tick 맨 앞에서 부른다 (죽은 뒤에도 불러도 된다).
function Core.Tick(dt)
    if dt and dt > 0.0 then frameDt = math.min(dt, 0.1); feelClock = feelClock + dt end
    if asc then asc:Tick(dt) end
    -- 동작 중에는 남은 속도로 미끄러지며 이동 방향으로 도는 것도 막는다
    if asc and not asc:HasTag("State.Dead") and Core.IsAnimLocked() then Core.Stop() end
    if poiseTimer > 0.0 then
        poiseTimer = poiseTimer - dt
        if poiseTimer <= 0.0 then poiseDamage = 0.0 end
    end
    if #projectiles > 0 then Core.TickProjectiles(dt) end
end

return Core
