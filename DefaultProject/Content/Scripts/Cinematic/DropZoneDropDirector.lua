-- DropZoneMain 시작 컷씬: 점령된 기지 탈환 강하 (17초, 자막 없음). Cine_IntroDirector 액터에 붙는다.
-- 이전 인트로(DropZoneIntroDirector.lua + DropZoneIntro.sequence)는 그대로 두었다. 씬의 ScriptPath만 바꾸면 되돌릴 수 있다.
--  0.0~ 3.4  선실: 붉은 경고등 아래 대기
--  3.4~ 6.6  작전 지도: 기지 곳곳의 아군 신호가 하나씩 붉게 꺼지고, 끝의 전송 게이트가 깜빡인다
--  6.6~ 9.6  해치: 경고등이 초록으로 바뀌고 해치가 내려가며 기지가 드러난다
--  9.6~12.6  강하: 첫 복도 쪽으로 곤두박질
-- 12.6~14.6  착지 직전: 아래 복도의 거미 무리가 올려다본다
-- 14.6~15.8  착지: 흙먼지 + 강한 흔들림 (거미 무리는 먼지 속으로 사라진다)
-- 15.8~17.0  합류: 시선을 들어 복도를 보며 플레이어 시점으로
-- 수송선 세트(Cine_Ship_*)는 하늘(z 68~72)에 떠 있으므로 컷씬이 끝나거나 건너뛰면 숨긴다.
-- 한 게임(GameInstance)에서 한 번만 재생한다. Space / Enter로 건너뛴다.
local Cinematic = require("Cinematic/CinematicPlayer")

local SPIDER_SPAWNER = "Cine_Drop_SpiderSpawner"
local SPIDER_CENTER = FVector(12.0, 22.0, 0.0)
local LANDING = FVector(12.0, 1.0, 0.05)
local SQUAD_DOTS = 8
local DOT_TIMES = { 3.9, 4.25, 4.55, 4.85, 5.1, 5.35, 5.55, 5.75 } -- 아군 신호가 붉게 바뀌는 시각
local LAMP_SWITCH = 6.9
local LAND_TIME = 14.62

local SHIP_PARTS = {
    "Cine_Ship_Floor", "Cine_Ship_Ceiling", "Cine_Ship_WallL", "Cine_Ship_WallR", "Cine_Ship_WallFront",
    "Cine_Ship_Hatch", "Cine_Ship_HatchFrameT", "Cine_Ship_BenchR", "Cine_Ship_BenchBackR",
    "Cine_Ship_RailL", "Cine_Ship_RailR", "Cine_Ship_LampRed", "Cine_Ship_LampGreen", "Cine_Ship_LampBase",
    "Cine_Ship_LightRed", "Cine_Ship_LightGreen", "Cine_Ship_LightFill",
    "Cine_Ship_MonitorFrame", "Cine_Ship_Monitor", "Cine_Ship_DotGate",
}
for i = 0, 4 do
    table.insert(SHIP_PARTS, "Cine_Ship_Rib" .. i)
    table.insert(SHIP_PARTS, "Cine_Ship_RibL" .. i)
    table.insert(SHIP_PARTS, "Cine_Ship_RibR" .. i)
end
for i = 0, 3 do
    table.insert(SHIP_PARTS, "Cine_Ship_StrapR" .. i)
    table.insert(SHIP_PARTS, "Cine_Ship_GripR" .. i)
end
for i = 0, SQUAD_DOTS - 1 do
    table.insert(SHIP_PARTS, "Cine_Ship_DotG" .. i)
    table.insert(SHIP_PARTS, "Cine_Ship_DotR" .. i)
end

local cine
local fired = {}
local dotsRed = 0
local cleaned = false

local function setVisible(name, visible)
    local actor = GetActorByName(name)
    if actor then actor:SetVisible(visible) end
end

local function once(key, time, now, action)
    if not fired[key] and now >= time then
        fired[key] = true
        action()
    end
end

-- 컷씬 전용 거미를 지운다 (게임플레이에는 남기지 않는다)
local function removeSpiders()
    SetGameValue("DropZoneIntroSpiders", 0)
    for _, actor in ipairs(FindActorsInRadius(SPIDER_CENTER, 10.0, "Enemy")) do
        if actor:IsValid() then actor:Destroy() end
    end
end

local function cleanup()
    if cleaned then return end
    cleaned = true
    for _, name in ipairs(SHIP_PARTS) do setVisible(name, false) end
    removeSpiders()
end

local function resetSet()
    for _, name in ipairs(SHIP_PARTS) do setVisible(name, true) end
    setVisible("Cine_Ship_LampGreen", false)
    for i = 0, SQUAD_DOTS - 1 do setVisible("Cine_Ship_DotR" .. i, false) end
end

local function updateEvents(t)
    once("spiders", 0.1, t, function() SetGameValue("DropZoneIntroSpiders", 1) end)

    -- 작전 지도: 아군 신호가 차례로 붉게, 게이트 표시는 깜빡임
    while dotsRed < SQUAD_DOTS and t >= DOT_TIMES[dotsRed + 1] do
        setVisible("Cine_Ship_DotG" .. dotsRed, false)
        setVisible("Cine_Ship_DotR" .. dotsRed, true)
        dotsRed = dotsRed + 1
    end
    if t >= 3.4 and t < 6.6 then
        setVisible("Cine_Ship_DotGate", math.floor(t / 0.25) % 2 == 0)
    end

    once("lamp", LAMP_SWITCH, t, function()
        setVisible("Cine_Ship_LampRed", false)
        setVisible("Cine_Ship_LampGreen", true)
    end)
    once("hatchShake", 7.2, t, function() pcall(function() StartCameraShake(0.35) end) end)
    once("jump", 9.65, t, function() pcall(function() StartCameraShake(0.7) end) end)
    once("fall1", 10.6, t, function() pcall(function() StartCameraShake(0.5) end) end)
    once("fall2", 11.6, t, function() pcall(function() StartCameraShake(0.6) end) end)

    once("land", LAND_TIME, t, function()
        removeSpiders()
        pcall(function() StartCameraShake(2.2) end)
        for _, path in ipairs({ "Particles/EnemySpiderSlam.particle", "Particles/BoostShockwave.particle" }) do
            pcall(function() SpawnParticle(path, LANDING, nil, { lifetime = 3.0 }) end)
        end
        pcall(function() SpawnParticle("Particles/EnemySpiderSlam.particle", LANDING + FVector(1.2, 0.8, 0.0), nil, { lifetime = 3.0 }) end)
        pcall(function() SpawnParticle("Particles/EnemySpiderSlam.particle", LANDING + FVector(-1.0, 1.4, 0.0), nil, { lifetime = 3.0 }) end)
    end)
    once("hide", 15.8, t, function()
        for _, name in ipairs(SHIP_PARTS) do setVisible(name, false) end
    end)
end

function BeginPlay()
    SetGameValue("MenuLastLevel", 1) -- 시작화면 이어하기용
    SetGameValue("DropZoneIntroSpiders", 0)
    local skip = GetGameValue("DropZoneDevPendingSection", 0) > 0 or GetGameValue("DropZoneIntroPlayed", 0) >= 1
    if skip then
        cleanup()
        return
    end
    SetGameValue("DropZoneIntroPlayed", 1)
    resetSet()
    cine = Cinematic.new({
        sequence = "Sequences/DropZoneDrop.sequence",
        duration = 17.0,
        blackoutAtStart = true,
        cues = {},
        onFinish = function() cleanup() end,
    })
    cine:Prepare()
end

function Tick(dt)
    if not cine then return end
    cine:Tick(dt)
    if cine.state == "playing" then updateEvents(cine.time) end
end

function EndPlay()
    if cine then cine:Shutdown(true) end
    cine = nil
end
