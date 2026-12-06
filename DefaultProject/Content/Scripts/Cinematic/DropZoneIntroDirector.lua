-- DropZoneMain 시작 컷씬 (13초). Cine_IntroDirector 액터에 붙는다.
-- 0.0~4.5  전경: 채석장 전체를 남서쪽 상공에서 훑음 + 타이틀
-- 4.5~8.6  게이트: 동쪽 끝 전송 게이트로 천천히 접근 (자막 없음)
-- 8.6~13.0 강하: 미로 입구 위에서 내려와 플레이어 시점으로 합류, 레터박스 해제 (자막 없음)
-- 한 게임(GameInstance)에서 처음 한 번 재생한다. Space / Enter로 건너뛴다.
local Cinematic = require("Cinematic/CinematicPlayer")

local cine

function BeginPlay()
    SetGameValue("MenuLastLevel", 1) -- 시작화면 이어하기용
    if GetGameValue("DropZoneDevPendingSection", 0) > 0 then return end
    if GetGameValue("DropZoneIntroPlayed", 0) >= 1 then return end
    SetGameValue("DropZoneIntroPlayed", 1)
    cine = Cinematic.new({
        sequence = "Sequences/DropZoneIntro.sequence",
        duration = 13.0,
        blackoutAtStart = true,
        cues = {
            { slot = "Title", text = "PROTOCOL : GTL", from = 0.8, to = 4.2 },
            { slot = "Subtitle", text = "채석장 강하 구역", from = 1.2, to = 4.2 },
        },
    })
    cine:Prepare()
end

function Tick(dt)
    if cine then cine:Tick(dt) end
end

function EndPlay()
    if cine then cine:Shutdown(true) end
    cine = nil
end
