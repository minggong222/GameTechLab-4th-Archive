-- 무전 자막 연출. 씬의 StoryRadio 액터에 붙는다 (DropZoneMain, DropZoneBoss).
--   - Story/Radio.lua가 게임 값으로 보낸 대사를 받아 줄을 세우고, 화면 아래 가운데에 한 줄씩 띄운다
--   - 화자마다 색·이름표가 다르고, 글자가 타자 치듯 나온다. 켜질 때 "칙", 꺼질 때 "틱" (데이비드는 시설 안내음)
--   - 게임 값(점령·포털·보스·체력·사망)을 직접 보고 그에 맞는 대사도 보낸다 (UpdateTriggers)
-- 위젯: Content/UI/Radio.widget (Tools/Story/make_story_assets.py가 만든다. LAYOUT은 그 자리와 같다)

local Lines = require("Story/StoryLines")
local Radio = require("Story/Radio")
-- 무전 음성 (영어, Tools/Story/make_voice_lines.py가 만든다). 없는 줄은 자막만 나온다
-- require는 부른 스크립트의 environment가 필요해서 pcall(require, ...)로 넘기면 안 된다 (함수로 감싼다)
local okVoice, VoiceLines = pcall(function() return require("Story/VoiceLines") end)
if not okVoice or type(VoiceLines) ~= "table" then
    print("[Radio] 음성 목록을 못 읽음: " .. tostring(VoiceLines))
    VoiceLines = {}
end
do
    local count = 0
    for _ in pairs(VoiceLines) do count = count + 1 end
    print("[Radio] 음성 " .. count .. "줄")
end
local VOICE_DIR = "Content/Sounds/Voice/"
local VOICE_VOLUME = 1.0
local VOICE_DELAY = 0.12         -- 켜짐 "칙" 소리 뒤에 말을 시작한다
local VOICE_TAIL = 0.35          -- 음성이 끝난 뒤 자막을 더 띄워 두는 시간

local WIDGET_PATH = "Content/UI/Radio.widget"
local Z_ORDER = 70
local TYPE_SPEED = 30.0          -- 초당 글자
local FADE_IN, FADE_OUT = 0.16, 0.22
local GAP = 0.18                 -- 줄 사이
local STALE = 20.0               -- 컷씬 등으로 이만큼 못 나간 줄은 버린다
local SLIDE = 16.0               -- 나타날 때 아래에서 올라오는 거리 (px)
-- 자막 높이: LAYOUT(위젯 기본 자리)에서 이만큼 옮긴다 (+ 아래로).
--   보병·메카·컷씬 모두 화면 맨 아래 (메카 HUD를 조금 가려도 자리를 바꾸지 않는다)
local SHIFT_LOW = 212            -- 패널 아랫변이 화면 아래 24px
local SOUND_OPEN = "Sounds/UI/RadioOpen.wav"
local SOUND_CLOSE = "Sounds/UI/RadioClose.wav"
local SOUND_CHIME = "Sounds/UI/ForgeChime.wav"

-- { 이름, x, y(아랫변), 너비, 높이 } — Radio.widget과 같다
local LAYOUT = {
    Panel = { 0, -236, 1080, 116 }, TopLine = { 0, -350, 1080, 2 }, BottomLine = { 0, -236, 1080, 1 },
    Accent = { -470, -252, 4, 84 }, Glow = { -468, -294, 90, 120 },
    Speaker = { -450, -306, 640, 30 }, Line = { -450, -252, 940, 46 },
    Bar0 = { 432, -308, 7, 7 }, Bar1 = { 443, -308, 7, 13 }, Bar2 = { 454, -308, 7, 19 }, Bar3 = { 465, -308, 7, 25 },
}

local widget, parts
local queue = {}
local current
local gapTimer = 0.0
local now = 0.0
local lastSeq = 0
local clearAt = 0
local said = {}          -- key → 마지막으로 나온 시각
local lastVariant = {}
local watch = {}         -- 게임 값 이전 값
local lowArmed = true
local lastDt = 0.0

local function Clamp(x, lo, hi) return math.max(lo, math.min(hi, x)) end

-- UTF-8 글자 단위로 자른다 (이 Lua에는 utf8 라이브러리가 없다)
local function Chars(text)
    local out, i, n = {}, 1, #text
    while i <= n do
        local c = text:byte(i)
        local len = c >= 0xF0 and 4 or c >= 0xE0 and 3 or c >= 0xC0 and 2 or 1
        out[#out + 1] = text:sub(i, i + len - 1)
        i = i + len
    end
    return out
end

local function Play(path, volume)
    pcall(function() PlaySound2D(path, volume or 0.6, 1.0) end)
end

-- 음성은 액터의 대사 채널(CinematicDialogue)로 튼다: 다른 소리가 말하는 동안 줄어들고(덕킹), 끊을 수 있다
local voiceChannel
local function VoiceChannel()
    if voiceChannel and voiceChannel:IsValid() then return voiceChannel end
    local ok, comp = pcall(function() return obj:EnsureDialogueAudio() end)
    voiceChannel = ok and comp or nil
    return voiceChannel
end

local function PlayVoice(path)
    local channel = VoiceChannel()
    if channel then
        local ok, length = pcall(function() return channel:PlayDialogueClip(path, VOICE_VOLUME) end)
        if ok and length and length > 0 then return end
    end
    Play(path, VOICE_VOLUME)
end

local function StopVoice()
    if voiceChannel and voiceChannel:IsValid() then pcall(function() voiceChannel:StopAudio() end) end
end

local function EnsureWidget()
    if widget and widget:IsValid() then return true end
    widget = CreateWidget(WIDGET_PATH)
    if not widget then
        print("[Radio] 위젯을 열 수 없음: " .. WIDGET_PATH)
        return false
    end
    widget:AddToViewport(Z_ORDER)
    parts = {}
    for name in pairs(LAYOUT) do parts[name] = widget:Find(name) end
    return true
end

local function Place(name, alpha, dy)
    local part = parts and parts[name]
    if not part or not part:IsValid() then return end
    local l = LAYOUT[name]
    part:SetOffsets(l[1], l[2] + dy + (current and current.shift or SHIFT_LOW), l[3], l[4])
end

-- 이 줄을 띄울 높이. 보병·메카·컷씬 모두 같은 자리(화면 맨 아래)에 띄운다.
-- 메카 HUD를 조금 가리더라도 자막 자리가 바뀌지 않는 편이 읽기 쉽다
local function LineShift()
    return SHIFT_LOW
end

local function Paint(alpha, line, speaker)
    if not parts then return end
    local c = speaker and speaker.color or { 1, 1, 1 }
    local dy = (1.0 - alpha) * SLIDE
    for name in pairs(LAYOUT) do Place(name, alpha, dy) end
    local function img(name, r, g, b, a)
        local p = parts[name]
        if p and p:IsValid() then p:SetImageColor(r, g, b, a) end
    end
    img("Panel", 0.01, 0.02, 0.03, 0.78 * alpha)
    img("TopLine", c[1], c[2], c[3], 0.55 * alpha)
    img("BottomLine", c[1], c[2], c[3], 0.18 * alpha)
    img("Accent", c[1], c[2], c[3], alpha)
    local pulse = current and (0.5 + 0.5 * math.sin(now * 9.0)) or 0
    img("Glow", c[1], c[2], c[3], (0.10 + 0.12 * pulse) * alpha)
    -- 신호 막대: 말하는 동안 흔들린다 (Bravo 6은 약하게 끊긴다)
    for i = 0, 3 do
        local strength = 1.0
        if current and current.typing then strength = 0.55 + 0.45 * math.abs(math.sin(now * (7 + i * 3) + i)) end
        if speaker and speaker.static then strength = strength * ((i < 2 or math.sin(now * 13 + i) > 0.3) and 0.8 or 0.12) end
        img("Bar" .. i, c[1], c[2], c[3], alpha * strength * 0.9)
    end
    local s, l = parts.Speaker, parts.Line
    if s and s:IsValid() then s:SetTextColor(c[1], c[2], c[3], alpha) end
    if l and l:IsValid() then
        local white = speaker and speaker.chime and { 1.0, 0.86, 0.72 } or { 0.94, 0.97, 1.0 }
        l:SetTextColor(white[1], white[2], white[3], alpha)
    end
end

local function Duration(text, hold)
    if hold then return hold end
    return Clamp(1.5 + #Chars(text) * 0.075, 2.3, 6.0)
end

-- 대사 항목 하나를 줄로 펼쳐 세운다
local function Enqueue(index)
    local entry = Lines.List[index]
    if not entry then return end
    local key = entry.key
    local last = said[key]
    if last then
        if entry.once ~= false then return end
        if now - last < (entry.repeatCooldown or 0) then return end
    end
    if entry.bark and (current or #queue > 0) then return end
    said[key] = now
    local list = entry.lines
    if entry.variants then
        local pick
        repeat pick = math.random(#entry.variants) until #entry.variants < 2 or pick ~= lastVariant[key]
        lastVariant[key] = pick
        list = { entry.variants[pick] }
    end
    for n, line in ipairs(list or {}) do
        -- 음성 파일 이름: <키>_<줄 번호>, variants는 <키>_<고른 번호>
        local voiceId = key .. "_" .. (entry.variants and lastVariant[key] or n)
        local item = { who = line[1], text = line[2], hold = line[3], cinematic = entry.cinematic, timed = entry.timed, at = now }
        -- voiceFiles[n] = { 경로, 초 }: 생성 음성 대신 따로 녹음한 파일 (메카 AI)
        local file = entry.voiceFiles and entry.voiceFiles[n]
        if file then
            item.voicePath, item.voiceLength, item.voiceName = file[1], file[2], key .. "_" .. n
        elseif VoiceLines[voiceId] then
            item.voicePath, item.voiceLength, item.voiceName = VOICE_DIR .. voiceId .. ".wav", VoiceLines[voiceId], voiceId
        end
        queue[#queue + 1] = item
    end
end

local function ReadMailbox()
    local seq = math.floor(GetGameValue("RadioSeq", 0))
    local clear = math.floor(GetGameValue("RadioClearAt", 0))
    if clear ~= clearAt then
        clearAt = clear
        queue = {}
        if current then current.closing = true end
    end
    -- 한 프레임에 슬롯 수보다 많이 밀리면 오래된 것은 덮였다
    lastSeq = math.max(lastSeq, seq - Radio.SLOTS)
    while lastSeq < seq do
        lastSeq = lastSeq + 1
        if lastSeq > clearAt then
            Enqueue(math.floor(GetGameValue("RadioLine" .. (lastSeq % Radio.SLOTS), 0)))
        end
    end
end

local function StartLine(line)
    local speaker = Lines.Speakers[line.who] or Lines.Speakers.CONTROL
    current = {
        speaker = speaker, chars = Chars(line.text), shown = 0, time = 0.0, cinematic = line.cinematic,
        duration = Duration(line.text, line.hold), typing = true, shift = LineShift(), timed = line.timed,
    }
    if line.voicePath then
        current.voicePath = line.voicePath
        current.voiceLength = line.voiceLength
        -- 말이 자막 시간보다 길면 자막을 늘린다 (컷씬 자막은 다음 줄이 그만큼 늦게 나온다)
        current.duration = math.max(current.duration, VOICE_DELAY + current.voiceLength + VOICE_TAIL)
    end
    if parts then
        if parts.Speaker then parts.Speaker:SetText(speaker.label) end
        if parts.Line then parts.Line:SetText("") end
    end
    Play(speaker.chime and SOUND_CHIME or SOUND_OPEN, speaker.chime and 0.55 or 0.5)
    print(string.format("[Radio] %s: %s%s", line.who, line.text, line.voiceName and ("  (음성 " .. line.voiceName .. ")") or ""))
end

local function UpdateLine(dt)
    local cine = GetGameValue("CinematicActive", 0) > 0
    if not current then
        gapTimer = gapTimer - dt
        if gapTimer > 0 then Paint(0) return end
        -- 컷씬 중에는 컷씬용 줄만 내보낸다. 오래 밀린 줄은 버린다
        while queue[1] and not queue[1].cinematic and now - queue[1].at > STALE do table.remove(queue, 1) end
        local nextLine = queue[1]
        if nextLine and (nextLine.cinematic or not cine) then
            table.remove(queue, 1)
            StartLine(nextLine)
        else
            Paint(0)
            return
        end
    end
    local line = current
    line.time = line.time + dt
    if line.voicePath and not line.voiceStarted and line.time >= VOICE_DELAY then
        line.voiceStarted = true
        PlayVoice(line.voicePath)
    end
    if cine and not line.cinematic then line.closing = true end
    -- 타자: 글자를 하나씩 늘린다
    local want = math.min(#line.chars, math.floor(line.time * TYPE_SPEED * (line.timed and 2 or 1)))
    if want ~= line.shown and parts and parts.Line then
        line.shown = want
        parts.Line:SetText(table.concat(line.chars, "", 1, want))
    end
    line.typing = want < #line.chars
    -- timed(컷씬 자막)는 hold가 전체 시간이다. 나머지는 타자 시간을 조금 더 준다
    local total = line.timed and line.duration or (line.duration + #line.chars / TYPE_SPEED * 0.35)
    if line.closing and not line.outAt then
        line.outAt = line.time
        -- 지워지거나 컷씬에 밀려 끊긴 줄은 음성도 바로 멈춘다
        if line.voiceStarted then StopVoice() end
    end
    if not line.outAt and line.time >= total then line.outAt = line.time end
    local alpha = Clamp(line.time / FADE_IN, 0, 1)
    if line.outAt then
        alpha = alpha * Clamp(1.0 - (line.time - line.outAt) / FADE_OUT, 0, 1)
        if alpha <= 0 then
            if not line.speaker.chime then Play(SOUND_CLOSE, 0.4) end
            current = nil
            gapTimer = GAP
            Paint(0)
            return
        end
    end
    Paint(alpha, line, line.speaker)
end

-- 게임 값을 보고 대사를 보낸다. 레벨이 열릴 때의 값은 기준으로만 삼는다 (전환 순간에만 말한다)
local WATCHED = {
    "DropZoneCapturedStarted", "CaptureState", "CaptureProgress", "PortalLocked", "PlayerDead",
    "BossActive", "BossDead",
}

local function Rose(name, threshold)
    local value = GetGameValue(name, 0)
    local before = watch[name] or 0
    return before < threshold and value >= threshold
end

local function IsMechaPilot()
    local player = GetPlayerPawn()
    if not player or not player:IsValid() then return false end
    local ok, fps = pcall(function() return player:SendMessage("IsFPSPlayer") end)
    return not (ok and fps == true)
end

-- 강하 패드 안내 "저기가 강하 패드다": 패드가 실제로 눈에 들어올 때 말한다.
--   광장은 오르막을 다 올라와야 패드가 보여서 거리만으로는 정할 수 없다. 그래서 시야를 본다:
--   광장 첫 웨이브가 시작된 뒤, 패드가 SIGHT_RANGE m 안 + 바라보는 방향 ±SIGHT_HALF_ANGLE도 안 +
--   눈에서 패드까지 레이가 지형·벽에 막히지 않음 → 이 상태가 SIGHT_HOLD초 이어지면.
--   보지 않고 패드 근처(PAD_NEAR m)까지 왔으면 그냥 말한다.
local CAPTURE_POINT = "Main_CapturePoint"
local SIGHT_RANGE = 80.0
local SIGHT_HALF_ANGLE = 40.0
local SIGHT_HOLD = 0.4
local SIGHT_INTERVAL = 0.15      -- 레이 검사 간격 (초)
local PAD_NEAR = 14.0
local PAD_RADIUS = 11.0          -- DropZoneCapturePoint CONFIG.radius. 레이가 패드 위에 맞으면 보이는 것
local EYE_HEIGHT = 0.7           -- 플레이어 액터 원점(캡슐 가운데)에서 눈까지
local sightCheckAt, sightTime = 0.0, 0.0

local function PlazaStarted()
    return GetGameValue("DropZoneWave_3_1", 0) >= 1 or GetGameValue("DropZoneQuickWave_3_1", 0) >= 1
end

-- 패드가 지금 보이나 (SIGHT_INTERVAL마다 한 번 검사, 그 사이에는 직전 결과)
local sightVisible = false
local function PadInSight(pad, player)
    if now < sightCheckAt then return sightVisible end
    sightCheckAt = now + SIGHT_INTERVAL
    sightVisible = false
    local eye = player.Location + FVector(0, 0, EYE_HEIGHT)
    local goal = pad.Location + FVector(0, 0, 0.5)
    local to = goal - eye
    local flat = math.sqrt(to.x * to.x + to.y * to.y)
    if flat > SIGHT_RANGE or flat < 0.01 then return false end
    local ok, forward = pcall(function() return player:GetForwardVector() end)
    if ok and forward then
        local fl = math.sqrt(forward.x * forward.x + forward.y * forward.y)
        if fl > 0.01 and (forward.x * to.x + forward.y * to.y) / (fl * flat) < math.cos(math.rad(SIGHT_HALF_ANGLE)) then
            return false
        end
    end
    -- 캡슐에 맞지 않게 패드 쪽으로 조금 나가서 쏜다
    local dir = to * (1.0 / to:Length())
    local origin = eye + dir * 0.6
    local hit = nil
    pcall(function() hit = Raycast(origin, dir) end)
    if hit then
        local h = hit - pad.Location
        local onPad = math.sqrt(h.x * h.x + h.y * h.y) <= PAD_RADIUS
        if not onPad and (hit - origin):Length() < (goal - origin):Length() - 1.0 then return false end
    end
    sightVisible = true
    return true
end

local function UpdateTriggers()
    -- 강하 패드가 눈에 들어옴 (광장에 들어와서, 점령을 시작하기 전에만)
    if not said.cap_approach and PlazaStarted()
        and GetGameValue("DropZoneCapturedStarted", 0) < 1 and GetGameValue("DropZoneCaptured", 0) < 1 then
        local pad, player = GetActorByName(CAPTURE_POINT), GetPlayerPawn()
        if pad and player and player:IsValid() then
            local d = pad.Location - player.Location
            local near = d.x * d.x + d.y * d.y <= PAD_NEAR * PAD_NEAR
            if near or PadInSight(pad, player) then
                sightTime = sightTime + (lastDt or 0)
            else
                sightTime = 0.0
            end
            if near or sightTime >= SIGHT_HOLD then
                print(string.format("[Radio] 강하 패드 보임 (%s, %.1fm)", near and "근처" or "시야", math.sqrt(d.x * d.x + d.y * d.y)))
                Radio.Say("cap_approach")
            end
        end
    end
    -- 점령
    if Rose("DropZoneCapturedStarted", 1) then Radio.Say("cap_start") end
    local state = GetGameValue("CaptureState", 0)
    if state ~= (watch.CaptureState or 0) then
        if state == 3 then Radio.Say("cap_leave") end
        if state == 4 then Radio.Say("cap_done") end
    end
    if state ~= 4 then
        if Rose("CaptureProgress", 0.5) then Radio.Say("cap_half") end
        if Rose("CaptureProgress", 0.85) then Radio.Say("cap_almost") end
    end
    if Rose("PortalLocked", 1) then Radio.Say("portal_locked") end
    -- 체력: 25% 아래로 떨어질 때 한 번, 45% 위로 회복하면 다시 건다
    local hp, maxHp = GetGameValue("PlayerHealth", 0), GetGameValue("PlayerMaxHealth", 0)
    -- 보스전에는 시작·사망 대사 말고는 무전을 하지 않는다 (체력 경고도 없음)
    local bossFight = GetGameValue("BossActive", 0) >= 1 and GetGameValue("BossDead", 0) < 1
    if maxHp > 0 and GetGameValue("PlayerDead", 0) < 1 and not bossFight then
        local ratio = hp / maxHp
        if lowArmed and ratio > 0 and ratio <= 0.25 then
            lowArmed = false
            Radio.Say(IsMechaPilot() and "low_hp_mecha" or "low_hp")
        elseif ratio >= 0.45 then
            lowArmed = true
        end
    end
    if Rose("PlayerDead", 1) then Radio.Say(IsMechaPilot() and "dead_mecha" or "dead") end
    -- 보스
    if GetGameValue("BossDead", 0) < 1 then
        if Rose("BossActive", 1) then Radio.Say("boss_intro") end
    end
    for _, name in ipairs(WATCHED) do watch[name] = GetGameValue(name, 0) end
end

function BeginPlay()
    lastSeq = math.floor(GetGameValue("RadioSeq", 0))
    clearAt = math.floor(GetGameValue("RadioClearAt", 0))
    for _, name in ipairs(WATCHED) do watch[name] = GetGameValue(name, 0) end
    SetGameValue("RadioBusy", 0)
    SetGameValue("RadioCinematicBusy", 0)
    SetGameValue("RadioOnline", 1)      -- 이 씬에 무전 패널이 있다 (Mecha/MechaDropDialogue.lua가 본다)
end

function Tick(dt)
    dt = dt or 0.0
    now = now + dt
    lastDt = dt
    if not EnsureWidget() then return end
    UpdateTriggers()
    ReadMailbox()
    UpdateLine(dt)
    SetGameValue("RadioBusy", (current or #queue > 0) and 1 or 0)
    -- 컷신용 줄이 나오거나 기다리는 중 (컷신이 대사를 다 듣고 끝나도록: Mecha/MechaDrop.lua)
    local cineBusy = current and current.cinematic and not current.outAt
    for _, item in ipairs(queue) do cineBusy = cineBusy or item.cinematic end
    SetGameValue("RadioCinematicBusy", cineBusy and 1 or 0)
end

function EndPlay()
    StopVoice()
    voiceChannel = nil
    if widget and widget:IsValid() then
        pcall(function() widget:RemoveFromViewport() end)
        pcall(function() widget:Destroy() end)
    end
    widget, parts, current = nil, nil, nil
    SetGameValue("RadioBusy", 0)
    SetGameValue("RadioCinematicBusy", 0)
    SetGameValue("RadioOnline", 0)
end
