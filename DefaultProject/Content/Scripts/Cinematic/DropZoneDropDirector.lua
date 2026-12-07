-- DropZoneMain 시작 컷씬: 점령된 기지 탈환 강하 (28.4초, 크레딧 포함). Cine_IntroDirector 액터에 붙는다.
-- 이전 인트로(DropZoneIntroDirector.lua + DropZoneIntro.sequence)는 그대로 두었다. 씬의 ScriptPath만 바꾸면 되돌릴 수 있다.
-- 무전 대사(cine_intro_1~7, 영어 음성) 길이에 맞춰 늘렸다. 시퀀스는 Tools/Story/retime_sequence.py로 같은 기준점을 썼다:
--   옛 17초 → 새 28.4초 "0:0,3.4:4.2,3.9:7.4,5.75:10.6,6.6:12.0,6.9:16.4,9.6:19.6,12.6:22.8,14.6:24.8,17:28.4"
--  0.0~ 4.2  선실: Mark1_olive는 해치 앞에 고정, 출구(+Y)를 바라보며 IdlePose        (대사 1 "케른 채석장 상공")
--  4.2~12.0  작전 지도: 아군 신호가 하나씩 붉게 꺼진다 (7.4~10.6)                    (대사 2 신호 확인, 3 전원 소실)
-- 12.0~19.6  해치: 경고등이 초록으로 바뀌고(16.4) 해치가 내려가며 기지가 드러난다      (대사 4 남은 건 너, 5 해치 개방)
-- 19.6~22.8  강하: 열린 착지장으로 접근                                              (대사 6 "강하한다")
-- 22.8~24.8  낙하산: 지면에 수직인 고정 탑뷰로 낙하산 윗면만 촬영. Olive는 숨긴다
-- 24.8~28.4  착륙 후: IdlePose의 Olive 얼굴로 접근하며 페이드 아웃                    (대사 7 착지 확인)
-- 28.4~      암전 상태에서 플레이어 1인칭 복원 후 화면을 밝힌다
-- 수송선 세트(Cine_Ship_*)는 하늘(z 68~72)에 떠 있으므로 컷씬이 끝나거나 건너뛰면 숨긴다.
-- 한 게임(GameInstance)에서 한 번만 재생한다. Space / Enter로 건너뛴다.
local Cinematic = require("Cinematic/CinematicPlayer")
local INTRO_START_BLACKOUT = 0.2 -- 실제 시퀀스 재생 확인 후에도 처음 화면을 가리는 시간(초)

-- 크레딧 위치: 1920x1080 UI 좌표, 화면 왼쪽 위가 (0, 0).
-- x는 오른쪽, y는 아래쪽으로 증가한다. 장면별 x, y를 수정하면 된다.
local CREDIT_LAYOUT = {
    cabin = {
        text = "KRAFTON JUNGLE\n GAME TECH LAB 4th",
        x = 110, y = 60, width = 1700, height = 220, -- 왼쪽 위 (아래 대사 자막과 겹치지 않게)
        from = 1.4, to = 3.9,
    },
    hatch = {
        text = "Team2 권성욱 김민곤 이재용 현동윤",
        x = 110, y = 60, width = 1700, height = 120, -- 왼쪽 위 (아래 대사 자막과 겹치지 않게)
        from = 12.6, to = 17.6,
    },
}

local PREVIEW_KEY = "DropZoneIntroEnemyPreview"
local MARK_NAME = "Cine_Drop_Mark1"
local PARACHUTE_NAME = "Cine_Drop_Parachute"
local JUMP_TIME = 9.6
local PARACHUTE_TIME = 12.6
local LAND_CUT_TIME = 14.6
-- Lua 표시 갱신과 시퀀서 카메라 컷의 프레임 차이를 가리도록 미리 전환한다.
local PARACHUTE_VISIBILITY_LEAD = 0.2
local PARACHUTE_SHOW_TIME = PARACHUTE_TIME - PARACHUTE_VISIBILITY_LEAD
local PARACHUTE_HIDE_TIME = LAND_CUT_TIME - PARACHUTE_VISIBILITY_LEAD
-- Main.scene의 Olive 메시 보정(-100 * 0.01 = -1m)을 유지하므로 액터 원점은 발보다 1m 높다.
local LANDING = FVector(12.0, -42.45, 1.035)
local BOOT_NAMES = { "Cine_Drop_BootL", "Cine_Drop_BootR" }
local SQUAD_DOTS = 8
local DOT_TIMES = { 7.4, 8.0, 8.5, 9.05, 9.5, 9.9, 10.25, 10.6 } -- 아군 신호가 붉게 바뀌는 시각 (대사 3과 함께)
local MAP_FROM, MAP_TO = 4.2, 12.0  -- 작전 지도 컷
local LAMP_SWITCH = 16.4
local CABIN_POSITION = FVector(12.0, -95.8, 69.5)

local SHIP_PARTS = {
    "Cine_Ship_Floor", "Cine_Ship_Ceiling", "Cine_Ship_WallL", "Cine_Ship_WallR", "Cine_Ship_WallFront",
    "Cine_Ship_Hatch", "Cine_Ship_HatchFrameT", "Cine_Ship_BenchR", "Cine_Ship_BenchBackR",
    "Cine_Ship_BenchL", "Cine_Ship_BenchBackL", "Cine_Ship_MonitorBounce",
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
for _, side in ipairs({ "L", "R" }) do
    for _, part in ipairs({ "DeckRail", "BenchBeam", "HatchTaskLamp", "HatchTaskLight" }) do
        table.insert(SHIP_PARTS, "Cine_Ship_" .. part .. side)
    end
    for i = 0, 3 do
        table.insert(SHIP_PARTS, "Cine_Ship_SeatHarness" .. side .. i)
        table.insert(SHIP_PARTS, "Cine_Ship_SeatBuckle" .. side .. i)
    end
    for i = 1, 3 do
        table.insert(SHIP_PARTS, "Cine_Ship_CeilingBrace" .. side .. i)
    end
end
for i = 0, SQUAD_DOTS - 1 do
    table.insert(SHIP_PARTS, "Cine_Ship_DotG" .. i)
    table.insert(SHIP_PARTS, "Cine_Ship_DotR" .. i)
end

local cine
local returnWidget, returnBlackout
local returnTime, holdReturnFrame = 0.0, false
local RETURN_FADE_IN = 0.55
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

local function cleanup()
    if cleaned then return end
    cleaned = true
    for _, name in ipairs(SHIP_PARTS) do setVisible(name, false) end
    SetGameValue(PREVIEW_KEY, 0)
    setVisible(MARK_NAME, false)
    setVisible(PARACHUTE_NAME, false)
    for _, name in ipairs(BOOT_NAMES) do setVisible(name, false) end
    SetGameValue("DropZoneIntroHideViewModel", 0)
end

-- 종료 시 기존 컷씬 위젯의 암전만 넘겨받아 카메라 복원을 가린다.
-- CinematicPlayer:Shutdown은 시퀀스·입력 잠금을 정상적으로 복원한다.
local function clearReturnFade()
    if returnWidget and returnWidget:IsValid() then
        returnWidget:RemoveFromViewport()
        returnWidget:Destroy()
    end
    returnWidget, returnBlackout = nil, nil
end

local function beginReturnFade(skipped)
    if skipped or not cine or not cine.widget or not cine.parts or not cine.parts.Blackout then return end
    returnWidget, returnBlackout = cine.widget, cine.parts.Blackout
    returnBlackout.Visible = true
    returnBlackout.Opacity = 1.0
    for name, part in pairs(cine.parts) do
        if name ~= "Blackout" and part:IsValid() then part.Visible = false end
    end
    -- 위젯의 수명은 이 Director가 맡고, 공통 Shutdown은 시점 복원만 진행한다.
    cine.widget = nil
    returnTime, holdReturnFrame = 0.0, true
end

local function updateReturnFade(dt)
    if not returnWidget then return end
    -- FPSCharacter가 다음 Tick에서 플레이어 카메라를 잡을 때까지 암전을 유지한다.
    if holdReturnFrame then
        holdReturnFrame = false
        return
    end
    returnTime = returnTime + math.max(0.0, dt or 0.0)
    if returnBlackout and returnBlackout:IsValid() then
        returnBlackout.Opacity = math.max(0.0, 1.0 - returnTime / RETURN_FADE_IN)
    end
    if returnTime >= RETURN_FADE_IN then clearReturnFade() end
end

local function resetSet()
    local olive = GetActorByName(MARK_NAME)
    if olive then olive.Location = CABIN_POSITION end
    for _, name in ipairs(BOOT_NAMES) do setVisible(name, false) end
    setVisible(MARK_NAME, true)
    setVisible(PARACHUTE_NAME, false)
    for _, name in ipairs(SHIP_PARTS) do setVisible(name, true) end
    setVisible("Cine_Ship_LampGreen", false)
    for i = 0, SQUAD_DOTS - 1 do setVisible("Cine_Ship_DotR" .. i, false) end
end

local function updateEvents(t)
    local credit = t >= CREDIT_LAYOUT.hatch.from and CREDIT_LAYOUT.hatch or CREDIT_LAYOUT.cabin
    local title = cine.parts and cine.parts.Title
    if title and title:IsValid() then
        -- Title의 왼쪽 아래 앵커·하단 정렬을 좌상단 기준 좌표로 변환한다.
        title:SetOffsets(credit.x, credit.y - 1080 + credit.height, credit.width, credit.height)
    end

    -- Olive는 선실에서 움직이지 않는다. 낙하 중에는 숨기고 착륙 컷에서만 지면으로 옮긴다.
    once("landPose", LAND_CUT_TIME, t, function()
        local olive = GetActorByName(MARK_NAME)
        if olive then olive.Location = LANDING end
    end)
    setVisible(MARK_NAME, t < JUMP_TIME or t >= LAND_CUT_TIME)
    setVisible(PARACHUTE_NAME, t >= PARACHUTE_SHOW_TIME and t < PARACHUTE_HIDE_TIME)

    -- 작전 지도: 아군 신호가 차례로 붉게, 게이트 표시는 깜빡임
    while dotsRed < SQUAD_DOTS and t >= DOT_TIMES[dotsRed + 1] do
        setVisible("Cine_Ship_DotG" .. dotsRed, false)
        setVisible("Cine_Ship_DotR" .. dotsRed, true)
        dotsRed = dotsRed + 1
    end
    if t >= MAP_FROM and t < MAP_TO then
        setVisible("Cine_Ship_DotGate", math.floor(t / 0.25) % 2 == 0)
    end

    once("lamp", LAMP_SWITCH, t, function()
        setVisible("Cine_Ship_LampRed", false)
        setVisible("Cine_Ship_LampGreen", true)
    end)
    once("hatchShake", 16.76, t, function() pcall(function() StartCameraShake(0.35) end) end)
    once("jump", 19.65, t, function() pcall(function() StartCameraShake(0.7) end) end)
    once("fall1", 20.67, t, function() pcall(function() StartCameraShake(0.5) end) end)
    once("fall2", 21.73, t, function() pcall(function() StartCameraShake(0.6) end) end)

    once("hide", 26.6, t, function()
        for _, name in ipairs(BOOT_NAMES) do setVisible(name, false) end
        for _, name in ipairs(SHIP_PARTS) do setVisible(name, false) end
    end)
end

function BeginPlay()
    SetGameValue(PREVIEW_KEY, 0)
    SetGameValue("DropZoneIntroHideViewModel", 0)
    local skip = GetGameValue("DropZoneDevPendingSection", 0) > 0 or GetGameValue("DropZoneIntroPlayed", 0) >= 1
    if skip then
        cleanup()
        return
    end
    SetGameValue("DropZoneIntroPlayed", 1)
    resetSet()
    SetGameValue("DropZoneIntroHideViewModel", 1)
    cine = Cinematic.new({
        sequence = "Sequences/DropZoneDrop.sequence",
        duration = 28.4,
        blackoutAtStart = true,
        startBlackoutHold = INTRO_START_BLACKOUT,
        cues = {
            { slot = "Title", text = CREDIT_LAYOUT.cabin.text, from = CREDIT_LAYOUT.cabin.from, to = CREDIT_LAYOUT.cabin.to },
            { slot = "Title", text = CREDIT_LAYOUT.hatch.text, from = CREDIT_LAYOUT.hatch.from, to = CREDIT_LAYOUT.hatch.to },
            -- 대사 (Docs/Story.md 2장): StoryLines의 cine_intro_* 키. 무전 자막칸에 나온다
            -- 한 줄이 끝나기 전에 다음 줄을 보내면 무전이 줄을 세워 뒤로 밀린다 (줄 길이 ≈ 음성 + 0.9초)
            { radio = "cine_intro_1", from = 0.5 },   -- 선실       0.5 ~ 4.0
            { radio = "cine_intro_2", from = 4.35 },  -- 작전 지도  4.35 ~ 7.0
            { radio = "cine_intro_3", from = 7.05 },  --            7.05 ~ 11.8 (신호가 꺼진다)
            { radio = "cine_intro_4", from = 12.1 },  -- 해치       12.1 ~ 15.4
            { radio = "cine_intro_5", from = 15.5 },  --            15.5 ~ 19.2 (경고등 초록, 해치 개방)
            { radio = "cine_intro_6", from = 19.35 }, -- 뛰어내린다 19.35 ~ 20.8
            { radio = "cine_intro_7", from = 24.95 }, -- 착지       24.95 ~ 28.0
        },
        onFinish = function(skipped)
            beginReturnFade(skipped)
            cleanup()
        end,
    })
    cine:Prepare()
end

function Tick(dt)
    if not cine then return end
    cine:Tick(dt)
    if cine.state == "playing" then updateEvents(cine.time) end
    updateReturnFade(dt)
end

function EndPlay()
    clearReturnFade()
    cleanup()
    if cine then cine:Shutdown(true) end
    cine = nil
end
