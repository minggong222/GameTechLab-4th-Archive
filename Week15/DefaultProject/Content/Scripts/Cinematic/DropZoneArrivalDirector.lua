-- DropZoneBoss 도착 컷씬 (12초). Cine_ArrivalDirector 액터에 붙는다.
-- 전송 출발 컷씬(DropZoneBossDepart, 메인맵)이 검은 화면으로 끝나고 레벨이 바뀌면 이어서 재생된다.
-- 무전 대사 음성 길이에 맞춰 늘렸다 (Tools/Story/retime_sequence.py "0:0,2.6:3.7,6.0:9.4,7.9:11.3,8.6:12.0").
--  0.0~ 3.7 도착실: 게이트에서 청백색 섬광이 걷히며 도착       (CONTROL 잡음 "신호가…")
--  3.7~ 9.4 용광로: 입구 아치 위에서 반응로까지 홀 전체를 훑음 + 타이틀 (FOUNDRY / 용광로 시설)
--                                                              (데이비드 "용광로에 오신 것을 환영합니다")
--  9.4~12.0 복귀: 도착실로 돌아와 플레이어 시점으로 합류, 레터박스 해제
local Cinematic = require("Cinematic/CinematicPlayer")
local Developer = require("DropZoneDeveloper")
local RunTimer = require("UI/RunTimer")

local cine

function BeginPlay()
    SetGameValue("MenuLastLevel", 2) -- 시작화면 이어하기용
    if GetGameValue("DropZoneDevPendingSection", 0) == 6 then
        SetGameValue("DropZoneDevPendingSection", 0)
        return
    end
    cine = Cinematic.new({
        sequence = "Sequences/DropZoneBossArrival.sequence",
        duration = 12.0,
        blackoutAtStart = true,
        cues = {
            { slot = "Title", text = "FOUNDRY", from = 4.2, to = 9.2 },
            { slot = "Subtitle", text = "용광로 시설", from = 4.8, to = 9.2 },
            { radio = "cine_arrive_1", from = 0.4 },   -- 도착실  0.4 ~ 3.7
            { radio = "cine_arrive_2", from = 3.75 },  -- 용광로  3.75 ~ 9.1
        },
    })
    cine:Prepare()
end

function Tick(dt)
    RunTimer.Tick(dt)
    if Developer.Tick(dt) then return end
    if cine then cine:Tick(dt) end
end

function EndPlay()
    if cine then cine:Shutdown(true) end
    cine = nil
end
