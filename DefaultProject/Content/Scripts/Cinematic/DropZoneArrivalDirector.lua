-- DropZoneBoss 도착 컷씬 (8.6초). Cine_ArrivalDirector 액터에 붙는다.
-- 전송 출발 컷씬(DropZoneBossDepart, 메인맵)이 검은 화면으로 끝나고 레벨이 바뀌면 이어서 재생된다.
-- 0.0~2.6 도착실: 게이트에서 청백색 섬광이 걷히며 도착 (자막 없음)
-- 2.6~6.0 용광로: 입구 아치 위에서 반응로까지 홀 전체를 훑음 + 타이틀 (FOUNDRY / 용광로 시설)
-- 6.0~8.6 복귀: 도착실로 돌아와 플레이어 시점으로 합류, 레터박스 해제 (자막 없음)
local Cinematic = require("Cinematic/CinematicPlayer")
local Developer = require("DropZoneDeveloper")

local cine

function BeginPlay()
    SetGameValue("MenuLastLevel", 2) -- 시작화면 이어하기용
    if GetGameValue("DropZoneDevPendingSection", 0) == 6 then
        SetGameValue("DropZoneDevPendingSection", 0)
        return
    end
    cine = Cinematic.new({
        sequence = "Sequences/DropZoneBossArrival.sequence",
        duration = 8.6,
        blackoutAtStart = true,
        cues = {
            { slot = "Title", text = "FOUNDRY", from = 2.9, to = 5.9 },
            { slot = "Subtitle", text = "용광로 시설", from = 3.3, to = 5.9 },
            { radio = "cine_arrive_1", from = 0.4 },
            { radio = "cine_arrive_2", from = 6.0 },
        },
    })
    cine:Prepare()
end

function Tick(dt)
    if Developer.Tick(dt) then return end
    if cine then cine:Tick(dt) end
end

function EndPlay()
    if cine then cine:Shutdown(true) end
    cine = nil
end
