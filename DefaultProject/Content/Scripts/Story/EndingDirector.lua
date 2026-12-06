-- 엔딩 + 크레딧. DropZoneBoss 씬의 StoryEnding 액터("GameFlow" 태그)에 붙는다.
-- 골렘이 죽으면(OnBossDead / 게임 값 BossDead) 시작한다. 시각은 죽은 순간부터 (초):
--    0.4  데이비드 마지막 방송                      (무전)
--    5.0  CONTROL "반응로 온도 하강…"               (무전)
--    6.0  조작 잠금, 레터박스, 쓰러진 골렘 주위를 천천히 도는 카메라
--   14.5  암전
--   16.5  작전 지도: Bravo 분대 신호 8개 (전부 붉게 꺼져 있다), 스캔
--   22.4  Bravo 6 신호가 다시 초록으로 켜진다 → Bravo 6 무전 → 아론 "데리러 간다."
--   38.5  지도가 사라지고 PROTOCOL : GTL 타이틀
--   47.5  크레딧이 올라간다 (Space를 누르고 있으면 빠르게)
--   크레딧이 끝나고 화면이 완전히 검어지면 쿠키: 어둠 속 발소리 → Bravo 6 "아론…? 너야?" → 데이비드 "공정을 재개합니다."
--         대사가 끝나고 COOKIE.tail초 뒤 타이틀 화면으로
-- 위젯: Content/UI/Ending.widget (Tools/Story/make_story_assets.py). MAP 좌표는 그 스크립트와 같다.

local Radio = require("Story/Radio")
local Scoreboard = require("UI/Scoreboard")

local WIDGET_PATH = "Content/UI/Ending.widget"
local Z_ORDER = 65
local SOUND_PING = "Sounds/UI/SignalPing.wav"
local SOUND_OPEN = "Sounds/UI/RadioOpen.wav"

local T = {
    forge = 0.4, control = 5.0, lock = 6.0, letterIn = 1.2,
    blackFrom = 14.5, blackTo = 16.2,
    mapIn = 16.5, mapInTo = 18.0, scan = 17.6, scanA = 18.0, scanB = 20.6, scanEnd = 23.2,
    flicker = 21.6, alive = 22.4, aliveLine = 22.6, bravo = 25.4, olive = 31.0,
    mapOut = 38.5, mapOutTo = 40.0,
    titleIn = 41.0, titleInTo = 42.5, titleOut = 47.0, titleOutTo = 48.5,
    credits = 47.5,
}
local CAMERA = { radius = 17.0, height = 6.5, endHeight = 4.0, lookUp = 2.2, orbit = 32.0, blend = 2.2, duration = 9.0 }
local LETTERBOX = 118
local MAP = {
    y = -90,
    bravo = { { -340, -130 }, { -225, 35 }, { -80, -175 }, { 35, 150 }, { 135, -55 }, { 270, 105 }, { 350, -150 }, { -300, 170 } },
    survivor = 6,
    w = 1000,
}
local SCROLL_SPEED = 64.0       -- px/s (1080 기준)
local FAST = 5.0
local FINAL_HOLD = 6.0
-- 쿠키 장면 (화면이 완전히 검어진 순간부터 초). 발소리는 플레이어 발소리 녹음을 낮은 피치로 다시 쓴다
local COOKIE = {
    start = 1.2,                                 -- 검은 화면에서 잠깐 쉰 뒤
    steps = { 0.0, 0.62, 1.22, 1.8, 2.36, 2.9 }, -- start 기준 발소리 시각 (점점 가까워진다)
    line = 3.6,                                  -- start 기준 무전 시각
    minLength = 9.0,                             -- 무전이 늦게 붙어도 이만큼은 기다린다
    maxLength = 20.0,                            -- 무전이 안 끝나도 이만큼 지나면 나간다
    tail = 2.2,                                  -- 마지막 대사가 사라진 뒤 정적
}
local FOOTSTEPS = { "Content/Sounds/footstep1.mp3", "Content/Sounds/footstep2.mp3", "Content/Sounds/footstep3.mp3" }

local CYAN = { 0.42, 0.88, 1.0 }
local RED = { 1.0, 0.24, 0.18 }
local GREEN = { 0.42, 1.0, 0.55 }
local WARM = { 1.0, 0.94, 0.82 }
local GREY = { 0.68, 0.74, 0.78 }

-- 크레딧. 종류: Big / Head / Name / Small, gap = 빈 줄(px). 마지막 줄은 화면 가운데에서 멈춘다
local CREDITS = {
    { "Big", "PROTOCOL : GTL" },
    { "Small", "케른 채석장 탈환 작전" },
    { gap = 150 },
    { "Head", "크래프톤 정글  ·  게임테크랩 4기" },
    { "Name", "2팀" },
    { gap = 110 },
    { "Head", "개발" },
    { "Name", "이재용" },
    { "Name", "권성욱" },
    { "Name", "현동윤" },
    { "Name", "김민곤" },
    { gap = 110 },
    { "Head", "등장인물" },
    { "Small", "아론  —  마지막 강하 요원" },
    { "Small", "CONTROL  —  작전관" },
    { "Small", "데이비드  —  케른 용광로 관리 AI" },
    { "Small", "Bravo 6  —  생존자" },
    { gap = 110 },
    { "Head", "특별히 감사한 분들" },
    { "Name", "크래프톤 정글" },
    { "Small", "그리고 함께 밤을 새운 게임테크랩 교육생분들" },
    { gap = 170 },
    { "Small", "Bravo 6  ·  구조 완료" },
    { "Small", "케른 채석장  ·  작전 종료" },
    { gap = 260 },
    { "Big", "THANK YOU FOR PLAYING" },
}
local HEIGHTS = { Big = 112, Head = 44, Name = 60, Small = 40 }
local SLOT_HEIGHT = { Big = 98, Head = 31, Name = 58, Small = 34 }
local COLORS = { Big = WARM, Head = CYAN, Name = { 0.95, 0.97, 1.0 }, Small = GREY }

local widget, parts = nil, {}
local started, time = false, 0.0
local boss, bossLocation
local camera, cameraYaw
local fired = {}
local scroll, creditItems, creditEnd, finalAt = 0.0, nil, 0.0, nil
local leaving = false
local cookieAt, cookieQuietAt = nil, nil

local function Clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end
local function Ramp(t, a, b) return Clamp((t - a) / (b - a), 0, 1) end
local function Smooth(x) x = Clamp(x, 0, 1) return x * x * (3 - 2 * x) end
local function Window(t, a, b, c, d) return Smooth(Ramp(t, a, b)) * (1 - Smooth(Ramp(t, c, d))) end

local function Part(name)
    local p = parts[name]
    if p == nil and widget then
        p = widget:Find(name) or false
        parts[name] = p
    end
    return p or nil
end
local function Img(name, c, a) local p = Part(name) if p then p:SetImageColor(c[1], c[2], c[3], a) end end
local function Txt(name, c, a) local p = Part(name) if p then p:SetTextColor(c[1], c[2], c[3], a) end end
local function SetText(name, value) local p = Part(name) if p then p:SetText(value) end end
local function Offsets(name, x, y, w, h) local p = Part(name) if p then p:SetOffsets(x, y, w, h) end end

local function Once(key, at, fn)
    if not fired[key] and time >= at then
        fired[key] = true
        fn()
    end
end

local function LookRotation(from, to)
    local look = to - from
    local horizontal = math.sqrt(look.x * look.x + look.y * look.y)
    return FRotator(math.deg(math.atan(-look.z, horizontal)), math.deg(math.atan(look.y, look.x)), 0)
end

-- 쓰러진 골렘 둘레를 천천히 돈다. 벽에 막히면 그만큼 당긴다
local function CameraPose(t)
    local center = bossLocation + FVector(0, 0, CAMERA.lookUp)
    local k = Smooth(Clamp(t / CAMERA.duration, 0, 1))
    local yaw = cameraYaw + math.rad(CAMERA.orbit) * k
    local height = CAMERA.height + (CAMERA.endHeight - CAMERA.height) * k
    local direction = FVector(math.cos(yaw), math.sin(yaw), height / CAMERA.radius):Normalize()
    local distance = CAMERA.radius
    local ok, hit = pcall(function() return Raycast(center, direction) end)
    if ok and hit then distance = math.min(distance, (hit - center):Length() - 1.0) end
    local position = center + direction * math.max(4.0, distance)
    return position, LookRotation(position, center)
end

local function StartCamera()
    if not bossLocation then return end
    local player = GetPlayerPawn()
    -- 플레이어 쪽에서 시작해 골렘 너머로 돈다 (처음에는 플레이어 기체도 같이 보인다)
    local from = player and player:IsValid() and (player.Location - bossLocation) or FVector(1, 0, 0)
    cameraYaw = math.atan(from.y, from.x) + math.rad(20)
    local position, rotation = CameraPose(0)
    pcall(function()
        camera = SpawnActor("ACameraActor", position, rotation, {})
        if camera then SetViewTargetWithBlend(camera, CAMERA.blend) end
    end)
end

local function UpdateCamera()
    if not camera or not camera:IsValid() then return end
    local position, rotation = CameraPose(time - T.lock)
    pcall(function()
        camera.Location = position
        camera.Rotation = rotation
    end)
end

local function EnsureWidget()
    if widget and widget:IsValid() then return true end
    widget = CreateWidget(WIDGET_PATH)
    if not widget then
        print("[Ending] 위젯을 열 수 없음: " .. WIDGET_PATH)
        return false
    end
    widget:AddToViewport(Z_ORDER)
    parts = {}
    SetText("MapTitle", "BRAVO SQUAD  ·  SIGNAL STATUS")
    SetText("MapSub", "케른 채석장  ·  신호 재탐색")
    SetText("OliveLabel", "아론")
    for i = 1, #MAP.bravo do SetText("Label" .. (i - 1), "B-" .. i) end
    SetText("TitleSub", "케른 채석장 탈환 작전  ·  작전 종료")
    SetText("Hint", "")
    return true
end

local function Start(actor)
    if started then return end
    started, time = true, 0.0
    boss = actor and actor:IsValid() and actor or GetActorByName("FoundryGolem")
    bossLocation = boss and boss:IsValid() and boss.Location or nil
    if not bossLocation then
        local player = GetPlayerPawn()
        bossLocation = player and player:IsValid() and player.Location or FVector(0, 0, 0)
    end
    EnsureWidget()
    print("[Ending] start")
end

-- 크레딧 줄을 크기별 칸에 나눠 담고, 각 줄의 위치를 미리 잰다
local function BuildCredits()
    creditItems = {}
    local used = { Big = 0, Head = 0, Name = 0, Small = 0 }
    local y = 0.0
    for _, entry in ipairs(CREDITS) do
        if entry.gap then
            y = y + entry.gap
        else
            local cls, value = entry[1], entry[2]
            local slot = "Credit" .. cls .. used[cls]
            used[cls] = used[cls] + 1
            SetText(slot, value)
            creditItems[#creditItems + 1] = { slot = slot, cls = cls, y = y }
            y = y + HEIGHTS[cls]
        end
    end
    local last = creditItems[#creditItems]
    -- 마지막 줄(감사 인사)이 화면 가운데에 오면 멈춘다
    creditEnd = 1080 + last.y + SLOT_HEIGHT[last.cls] * 0.5 - 540
end

local function UpdateCredits(dt)
    if time < T.credits then return end
    if not creditItems then BuildCredits() end
    local fast = IsKeyDown("space")
    if scroll < creditEnd then
        scroll = math.min(creditEnd, scroll + dt * SCROLL_SPEED * (fast and FAST or 1.0))
    elseif not finalAt then
        finalAt = time
    end
    for _, item in ipairs(creditItems) do
        local y = 1080 + item.y - scroll
        local h = SLOT_HEIGHT[item.cls]
        local center = y + h * 0.5
        local alpha = Smooth(Ramp(center, 1080, 940)) * Smooth(Ramp(center, 0, 150))
        Offsets(item.slot, 0, y, 1500, h * 1.45)
        Txt(item.slot, COLORS[item.cls], alpha)
    end
    local hint = finalAt and 0 or 0.55 * Ramp(time, T.credits + 1.0, T.credits + 2.0)
    SetText("Hint", "SPACE  빠르게")
    Txt("Hint", GREY, hint)
end

local function UpdateMap()
    local a = Window(time, T.mapIn, T.mapInTo, T.mapOut, T.mapOutTo)
    local y0 = MAP.y
    Img("MapBack", { 0.01, 0.03, 0.04 }, 0.86 * a)
    Img("MapGrid", CYAN, 0.15 * a)
    for _, edge in ipairs({ "MapEdgeTop", "MapEdgeBottom", "MapEdgeLeft", "MapEdgeRight" }) do Img(edge, CYAN, 0.45 * a) end
    Txt("MapTitle", CYAN, a)
    Txt("MapSub", GREY, 0.8 * a)
    -- 스캔 막대: 두 번 훑는다
    local sweep
    if time >= T.scanA and time < T.scanB then sweep = (time - T.scanA) / (T.scanB - T.scanA)
    elseif time >= T.scanB and time < T.scanEnd then sweep = (time - T.scanB) / (T.scanEnd - T.scanB) end
    if sweep then
        Offsets("MapScan", -MAP.w / 2 + sweep * MAP.w, y0, 160, 540)
        Img("MapScan", CYAN, 0.35 * a * math.sin(sweep * math.pi))
    else
        Img("MapScan", CYAN, 0)
    end
    -- 아론 (지금 여기)
    local beat = 0.5 + 0.5 * math.sin(time * 3.0)
    Img("OliveDot", CYAN, a)
    Img("OliveGlow", CYAN, (0.25 + 0.2 * beat) * a)
    Txt("OliveLabel", CYAN, 0.9 * a)
    -- Bravo 분대: 붉게 꺼진 신호. Bravo 6만 깜빡이다 초록으로 켜진다
    local alive = time >= T.alive
    for i = 1, #MAP.bravo do
        local index = i - 1
        local survivor = i == MAP.survivor
        local c, dotA, glowA = RED, (0.45 + 0.1 * math.sin(time * 1.7 + i)) * a, 0.08 * a
        if survivor and time >= T.flicker and not alive then
            local on = math.floor((time - T.flicker) * 11) % 2 == 0
            c, dotA, glowA = on and GREEN or RED, a, on and 0.35 * a or 0.08 * a
        elseif survivor and alive then
            c, dotA, glowA = GREEN, a, (0.35 + 0.25 * beat) * a
        end
        Img("Dot" .. index, c, dotA)
        Img("Glow" .. index, c, glowA)
        Txt("Label" .. index, survivor and alive and GREEN or GREY, (survivor and alive and 1.0 or 0.6) * a)
    end
    if alive then
        SetText("Label" .. (MAP.survivor - 1), "B-" .. MAP.survivor .. "  ·  생존")
        -- 퍼져 나가는 고리
        local p = ((time - T.alive) % 1.5) / 1.5
        local size = 30 + 230 * p
        local s = MAP.bravo[MAP.survivor]
        Offsets("Ring", s[1], s[2] + y0, size, size)
        Img("Ring", GREEN, (1 - p) * 0.7 * a)
        SetText("MapStatus", "응답 1 / 8   —   Bravo 6 생존 확인")
        Txt("MapStatus", GREEN, a)
    else
        Img("Ring", GREEN, 0)
        local dots = string.rep(".", math.floor(time * 2.5) % 4)
        SetText("MapStatus", "응답 0 / 8   신호 탐색 중" .. dots)
        Txt("MapStatus", GREY, 0.8 * a)
    end
end

local function UpdateTitle()
    local a = Window(time, T.titleIn, T.titleInTo, T.titleOut, T.titleOutTo)
    Txt("Title", WARM, a)
    local line = Smooth(Ramp(time, T.titleIn + 0.4, T.titleIn + 2.4))
    Offsets("TitleLine", 0, 52, 1000 * line, 2)
    Img("TitleLine", CYAN, 0.8 * a)
    Txt("TitleSub", GREY, Window(time, T.titleIn + 1.2, T.titleIn + 2.4, T.titleOut, T.titleOutTo))
end

local function UpdateScreen()
    local black = Smooth(Ramp(time, T.blackFrom, T.blackTo))
    Img("Blackout", { 0, 0, 0 }, black)
    Img("Vignette", { 0, 0, 0 }, 0.7 * Smooth(Ramp(time, T.lock, T.lock + 1.5)) * (1 - black))
    local letter = LETTERBOX * Smooth(Ramp(time, T.lock, T.lock + T.letterIn))
    Offsets("LetterTop", 0, 0, 4000, letter)
    Offsets("LetterBottom", 0, 0, 4000, letter)
    local fade = finalAt and Smooth(Ramp(time, finalAt + FINAL_HOLD, finalAt + FINAL_HOLD + 2.0)) or 0
    Img("Fade", { 0, 0, 0 }, fade)
    return fade
end

-- 크레딧 뒤 쿠키 장면. 화면은 검은 채로 소리와 무전만 나온다 (무전 위젯이 엔딩 위젯보다 위에 있다)
local function Leave()
    if leaving then return end
    leaving = true
    local function ToTitle()
        SetGameValue("CinematicActive", 0)
        print("[Ending] done → Title")
        OpenLevel("Title")
    end
    -- 이번 판을 깼으면 클리어 타임을 스코어보드에 남기고 나서 타이틀로 (개발자 엔딩 Shift+9는 기록 없이 바로)
    local clearTime = GetGameValue("RunClearTime", 0)
    if GetGameValue("RunCleared", 0) >= 1 and clearTime > 0 then
        SetGameValue("RunCleared", 0)
        Scoreboard.Open(clearTime, ToTitle)
        return
    end
    ToTitle()
end

local function UpdateCookie()
    if not cookieAt then
        cookieAt = time
        print("[Ending] 쿠키 장면")
    end
    local base = cookieAt + COOKIE.start
    for i, at in ipairs(COOKIE.steps) do
        Once("cookieStep" .. i, base + at, function()
            local path = FOOTSTEPS[(i - 1) % #FOOTSTEPS + 1]
            local volume = 0.18 + 0.07 * i
            pcall(function() PlaySound2D(path, volume, 0.82) end)
        end)
    end
    Once("cookieLine", base + COOKIE.line, function() Radio.Say("end_cookie") end)
    local elapsed = time - cookieAt
    if elapsed >= COOKIE.maxLength then Leave() return end
    if elapsed < COOKIE.minLength then return end
    if Radio.Busy() then
        cookieQuietAt = nil
    else
        cookieQuietAt = cookieQuietAt or time
        if time - cookieQuietAt >= COOKIE.tail then Leave() end
    end
end


function OnBossDead(actor)
    Start(actor)
end

function BeginPlay()
    started = false
    SetGameValue("DropZoneDevEnding", 0)
end

function Tick(dt)
    dt = dt or 0.0
    if not started then
        -- 개발자 모드 Shift + 9 (DropZoneDeveloper.lua)도 엔딩을 연다
        if GetGameValue("BossDead", 0) >= 1 or GetGameValue("DropZoneDevEnding", 0) >= 1 then
            SetGameValue("DropZoneDevEnding", 0)
            Start(nil)
        end
        return
    end
    if Scoreboard.IsOpen() then Scoreboard.Tick(dt) return end
    if not EnsureWidget() then return end
    time = time + dt
    if boss and boss:IsValid() then bossLocation = boss.Location end

    Once("forge", T.forge, function() Radio.Say("end_forge") end)
    Once("control", T.control, function() Radio.Say("end_control") end)
    Once("lock", T.lock, function()
        SetGameValue("CinematicActive", 1)
        StartCamera()
    end)
    Once("scan", T.scan, function() Radio.Say("end_scan") end)
    Once("ping", T.alive, function()
        pcall(function() PlaySound2D(SOUND_PING, 0.7, 1.0) end)
    end)
    Once("aliveLine", T.aliveLine, function() Radio.Say("end_alive") end)
    Once("bravo", T.bravo, function()
        pcall(function() PlaySound2D(SOUND_OPEN, 0.5, 0.8) end)
        Radio.Say("end_bravo")
    end)
    Once("olive", T.olive, function() Radio.Say("end_aaron") end)
    -- 암전된 뒤에는 카메라가 보이지 않는다: 더 돌릴 필요 없다
    if time < T.blackTo + 0.5 then UpdateCamera() end

    UpdateMap()
    UpdateTitle()
    UpdateCredits(dt)
    if UpdateScreen() >= 1.0 then UpdateCookie() end
end

function EndPlay()
    if widget and widget:IsValid() then
        pcall(function() widget:RemoveFromViewport() end)
        pcall(function() widget:Destroy() end)
    end
    widget, parts = nil, {}
    if camera and camera:IsValid() then pcall(function() camera:Destroy() end) end
    camera = nil
end
