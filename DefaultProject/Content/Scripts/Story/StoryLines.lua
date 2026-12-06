-- PROTOCOL : GTL 대사 데이터. 줄거리·배치는 Docs/Story.md.
-- 대사를 띄우려면: local Radio = require("Story/Radio"); Radio.Say("키")
--
-- 항목:
--   key            Radio.Say가 찾는 이름
--   lines          { { 화자, 대사 }, ... } 차례로 나온다
--   variants       lines 대신: 이 중 하나를 무작위로 (직전에 고른 것은 피한다)
--   once           기본 true: 한 레벨에서 한 번만. false면 repeatCooldown초마다 다시 나올 수 있다
--   repeatCooldown once = false일 때 다시 나오기까지 (초)
--   bark           true면 다른 무전이 나오거나 기다리는 중일 때 그냥 버린다 (반복 잡담)
--   cinematic      true면 컷씬(CinematicActive) 중에도 나온다 (엔딩)
--   hold           각 줄을 띄워 둘 시간을 직접 정한다 (초). 없으면 글자 수로 정한다
--   timed          컷씬 자막용: hold가 타자 시간까지 포함한 전체 시간이고, 글자를 두 배 빨리 친다
--                  (컷씬 cues의 { radio = "키", from = 초 }가 정해진 시각에 보낸다. hold = 다음 줄 시각 - from - 0.42)
-- 화자 ID(코드용): CONTROL(작전관) / DAVID(데이비드, 케른 용광로 관리 AI, 시설 방송) / AARON(아론, 플레이어) / BRAVO6(Bravo 분대 생존자)
-- 화면에 나오는 이름은 Speakers의 label이다

local Lines = {}

Lines.Speakers = {
    CONTROL = { label = "CONTROL", color = { 0.42, 0.88, 1.0 } },
    DAVID = { label = "데이비드  ·  KERN FACILITY", color = { 1.0, 0.56, 0.2 }, chime = true },
    AARON = { label = "아론", color = { 0.78, 1.0, 0.62 } },
    BRAVO6 = { label = "BRAVO 6", color = { 0.42, 1.0, 0.55 }, static = true },
    MECHA = { label = "기체 AI", color = { 0.88, 0.94, 1.0 } },
}

Lines.List = {
    -- 컷씬 자막 (CinematicPlayer의 cues { radio = 키, from = 초 }가 그 시각에 보낸다). 무전 자막칸에 나온다
    -- 인트로 (Cinematic/DropZoneDropDirector.lua)
    { key = "cine_intro_1", cinematic = true, timed = true, lines = { { "CONTROL", "아론, 들리나. 케른 채석장 상공이다.", 3.05 } } },
    { key = "cine_intro_2", cinematic = true, timed = true, lines = { { "CONTROL", "Bravo 분대 신호 확인 중…", 2.25 } } },
    { key = "cine_intro_3", cinematic = true, timed = true, lines = { { "CONTROL", "…Bravo 4, 5… 응답 없음. 전원 신호 소실.", 4.4 } } },
    { key = "cine_intro_4", cinematic = true, timed = true, lines = { { "CONTROL", "남은 건 너 하나다. 강하 패드부터 되찾는다.", 2.9 } } },
    { key = "cine_intro_5", cinematic = true, timed = true, lines = { { "CONTROL", "패드를 잡으면 메카를 내려 주겠다. 해치 개방.", 3.35 } } },
    { key = "cine_intro_6", cinematic = true, timed = true, lines = { { "AARON", "강하한다.", 1.05 } } },
    { key = "cine_intro_7", cinematic = true, timed = true, lines = { { "CONTROL", "착지 확인. 행운을 빈다, 아론.", 2.65 } } },
    -- 전송 게이트 출발 (DropZoneBossPortal.lua)
    { key = "cine_depart_1", cinematic = true, timed = true, lines = { { "CONTROL", "반대편은 우리도 모른다. 끊기면 네 판단대로 해.", 4.26 } } },
    { key = "cine_depart_2", cinematic = true, timed = true, lines = { { "AARON", "늘 그랬잖아.", 1.4 } } },
    -- 용광로 도착 (Cinematic/DropZoneArrivalDirector.lua)
    { key = "cine_arrive_1", cinematic = true, timed = true, lines = { { "CONTROL", "(잡음) …아론… 신호가…", 2.86 } } },
    { key = "cine_arrive_2", cinematic = true, timed = true, lines = { { "DAVID", "용광로에 오신 것을 환영합니다. 마지막 검수를 시작합니다.", 5.0 } } },

    -- 튜토리얼 (DropZoneTutorial.lua 카드가 바뀔 때)
    { key = "tut_Card_Move", lines = { { "CONTROL", "장비 점검. 천천히 앞으로." } } },
    { key = "tut_Card_Sprint", lines = { { "CONTROL", "탁 트인 구역이다. 머물지 말고 달려." } } },
    { key = "tut_Card_WallRun", lines = { { "CONTROL", "벽을 타. 로봇들은 위를 잘 못 본다." } } },
    { key = "tut_Card_Combat", lines = { { "CONTROL", "앞에 반응 하나. 시설 경비 드론이다." } } },
    { key = "tut_killed", lines = {
        { "CONTROL", "…잠깐. 저건 Bravo 2의 소총이다." },
        { "CONTROL", "챙겨 둬. 그 친구도 그걸 바랄 거다." },
    } },
    { key = "tut_pickup_nag", lines = { { "CONTROL", "맨손으로 갈 생각은 아니겠지. 총 주워." } } },
    { key = "tut_pickedup", lines = { { "AARON", "…잠깐만 빌려 쓸게." } } },
    { key = "tut_Card_Weapon", lines = { { "CONTROL", "탄은 넉넉하지 않다. 침착하게 쏴." } } },

    -- 미로
    { key = "Maze_w1_start", lines = {
        { "DAVID", "케른 채석장에 오신 것을 환영합니다." },
        { "DAVID", "현재 외부인 출입은 허가되지 않습니다." },
        { "CONTROL", "시설 방송이 아직 살아 있군. 무시해." },
        { "CONTROL", "작업 로봇들이 무장을 달았다. 조심해." },
    } },
    { key = "Maze_w1_clear", lines = { { "CONTROL", "통로 확보. 북쪽 출구로." } } },

    -- 야적장
    { key = "Yard_w1_start", lines = { { "CONTROL", "야적장이다. 엄폐물 뒤에 숨어 있을 거야." } } },
    { key = "Yard_w1_clear", lines = {
        { "CONTROL", "로봇 일련번호가 전부 새 거다." },
        { "CONTROL", "누군가 최근에 찍어 내고 있어." },
    } },
    { key = "Yard_w2_start", lines = { { "DAVID", "불량 개체를 감지했습니다. 회수반을 보냅니다." } } },
    { key = "Yard_w2_clear", lines = {
        { "CONTROL", "'불량 개체'라. 우릴 그렇게 부르는군." },
        { "CONTROL", "언덕 위가 광장이다. 강하 패드가 거기 있다." },
    } },

    -- 광장 · 점령
    { key = "Plaza_w1_start", lines = { { "CONTROL", "광장으로 오르는 길목이다. 놈들이 막고 있다. 뚫어." } } },
    -- 언덕을 올라 강하 패드(Main_CapturePoint)가 실제로 눈에 들어오면 (RadioDirector가 시야 레이로 본다)
    { key = "cap_approach", lines = {
        { "CONTROL", "저기가 강하 패드다." },
        { "CONTROL", "위에 올라서면 신호기를 다시 맞춘다." },
    } },
    { key = "cap_start", lines = {
        { "CONTROL", "좋아, 그대로 버텨. 25초면 된다." },
        { "DAVID", "강하 패드 무단 사용 감지. 전 작업반, 광장으로." },
    } },
    { key = "cap_half", lines = { { "CONTROL", "절반이다. 버텨!" } } },
    { key = "cap_leave", once = false, repeatCooldown = 12, lines = { { "CONTROL", "패드에서 벗어났다! 신호가 끊긴다, 돌아가!" } } },
    { key = "cap_almost", lines = { { "CONTROL", "거의 다 됐다. 조금만!" } } },
    -- 점령 완료 → 메카 강하 컷신(Mecha/MechaDrop.lua)까지 이어지는 줄은 cinematic: 컷신이 켜져도 끊기지 않는다
    { key = "cap_done", cinematic = true, lines = {
        { "CONTROL", "신호 고정! 메카 강하 승인!" },
        { "DAVID", "전 개체, 회수 우선순위 최상." },
    } },

    -- 메카 강하 (Mecha/MechaDrop.lua). 순서: drop_warn → mecha_ai_backup(낙하) → drop_landed → mecha_ai_controls
    { key = "drop_warn", cinematic = true, lines = { { "CONTROL", "궤도 투하! 고리 밖으로 물러나!" } } },
    { key = "drop_landed", cinematic = true, lines = { { "CONTROL", "착지 확인. 네 기체다, 아론." } } },
    -- 메카에 탑재된 AI (Mecha/MechaDropDialogue.lua). 음성은 따로 녹음한 파일: voiceFiles[줄] = { 경로, 초 }
    { key = "mecha_ai_backup", cinematic = true, voiceFiles = { { "Audio/MechaDialogue/PilotBackup.wav", 2.17 } },
        lines = { { "MECHA", "파일럿, 지원하러 왔습니다." } } },
    { key = "mecha_ai_controls", cinematic = true, voiceFiles = { { "Audio/MechaDialogue/PilotControls.wav", 2.12 } },
        lines = { { "MECHA", "파일럿, 조종을 맡으십시오." } } },
    { key = "drop_boarded", lines = {
        { "AARON", "탑승 완료. 이제 내 차례야." },
        { "CONTROL", "쓸어버려. 1·2·3번에 광역 무장이 있다." },
    } },
    { key = "skill1", lines = { { "CONTROL", "좋아, 주변을 전부 쓸어버려!" } } },
    { key = "skill2", lines = { { "CONTROL", "지면 충격 확인. 무리째 날려 버려." } } },
    { key = "skill3", lines = { { "CONTROL", "정면으로 몰아넣고 베어 버려!" } } },
    { key = "Plaza_w2_clear", lines = {
        { "CONTROL", "광장 정리 완료. 게이트까지 길을 연다." },
        { "CONTROL", "동쪽 화물 구역으로." },
    } },

    -- 화물 구역 · 창고 (메카)
    { key = "Freight_w1_start", lines = { { "CONTROL", "화물 구역. 운반 로봇들이 포대로 바뀌었다." } } },
    { key = "Freight_w2_start", lines = { { "DAVID", "해당 기체는 시설 자산이 아닙니다. 해체를 시작합니다." } } },
    { key = "Freight_w2_clear", lines = { { "CONTROL", "좋아. 창고만 지나면 게이트다." } } },
    { key = "Depot_w1_start", lines = { { "CONTROL", "창고다. 놈의 생산 라인이 가깝다." } } },
    -- 엔딩 복선: Bravo 주파수에 잡음 (엔딩에서 Bravo 6 신호가 다시 켜진다)
    { key = "Depot_w2_clear", lines = {
        { "CONTROL", "…잠깐. 방금 Bravo 주파수에 잡음이 섞였다." },
        { "AARON", "누구야?" },
        { "CONTROL", "…아니다. 신호 없음. 계속 가." },
    } },
    { key = "Depot_w3_start", lines = {
        { "DAVID", "게이트 접근 금지. 게이트 접근 금지. 게이트 접근—" },
        { "CONTROL", "방송이 꼬인다. 놈이 당황한 거야. 밀어붙여!" },
    } },
    { key = "Depot_w3_clear", lines = { { "CONTROL", "게이트 앞 확보. 저 너머가 용광로다." } } },
    { key = "portal_locked", once = false, repeatCooldown = 15, lines = { { "CONTROL", "게이트가 잠겨 있다. 강하 패드부터 잡아." } } },

    -- 보스전: 시작할 때만 (RadioDirector가 BossActive를 본다). 싸우는 동안에는 무전이 없고, 죽으면 dead / dead_mecha
    { key = "boss_intro", lines = {
        { "DAVID", "이 몸이 케른의 마지막 공정입니다." },
        { "DAVID", "불량품은 녹여서 다시 만듭니다. Bravo 분대처럼." },
        { "AARON", "…네가 그 사람들을." },
    } },

    -- 엔딩 (Story/EndingDirector.lua)
    { key = "end_forge", cinematic = true, lines = {
        { "DAVID", "공정… 중단… 케른 채석장… 운영을…", 3.4 },
        { "DAVID", "…종료합니다.", 2.4 },
    } },
    { key = "end_control", cinematic = true, lines = {
        { "CONTROL", "…반응로 온도 하강. 시설 전체 정지." },
        { "CONTROL", "해냈어, 아론." },
    } },
    { key = "end_scan", cinematic = true, lines = { { "CONTROL", "Bravo 분대 신호… 다시 확인한다.", 3.2 } } },
    { key = "end_alive", cinematic = true, lines = { { "CONTROL", "…잠깐. Bravo 6, 신호 살아 있다!", 3.0 } } },
    { key = "end_bravo", cinematic = true, lines = {
        { "BRAVO6", "…여기는… Bravo 6…", 2.6 },
        { "BRAVO6", "용광로 지하… 냉각실이다…", 2.8 },
        { "BRAVO6", "아직… 살아 있다…", 2.8 },
    } },
    { key = "end_aaron", cinematic = true, lines = {
        { "AARON", "데리러 간다.", 2.6 },
        { "CONTROL", "…그래. 다 같이 돌아오는 거다.", 3.0 },
    } },

    -- 쿠키 (크레딧 뒤 검은 화면, EndingDirector UpdateCookie): 발소리가 다가오고, 아론인 줄 알았는데…
    { key = "end_cookie", cinematic = true, lines = {
        { "BRAVO6", "…발소리…", 2.2 },
        { "BRAVO6", "아론…? 너야?", 2.6 },
        { "DAVID", "예비 전원 연결.", 2.2 },
        { "DAVID", "…케른 공정을 재개합니다.", 3.2 },
    } },

    -- 반복 잡담
    { key = "wave_start", once = false, repeatCooldown = 6, bark = true, variants = {
        { "CONTROL", "다음 놈들 온다." },
        { "CONTROL", "반응 다수, 접근 중." },
        { "CONTROL", "쉴 틈은 없겠군. 준비해." },
        { "CONTROL", "신호 잡혔다. 사방에서 온다." },
    } },
    { key = "wave_clear", once = false, repeatCooldown = 6, bark = true, variants = {
        { "CONTROL", "구역 정리." },
        { "CONTROL", "깔끔하다. 다음으로." },
        { "CONTROL", "잠깐 숨 돌려. 금방 또 온다." },
        { "CONTROL", "이 구역 신호 없음. 이동해." },
    } },
    { key = "low_hp", once = false, repeatCooldown = 20, variants = {
        { "CONTROL", "아론, 바이탈이 위험해! 물러나!" },
        { "CONTROL", "피격이 너무 많다. 엄폐해!" },
    } },
    { key = "low_hp_mecha", once = false, repeatCooldown = 20, variants = {
        { "CONTROL", "장갑이 버티지 못한다! 거리 벌려!" },
        { "CONTROL", "기체 손상 심각! 무리하지 마!" },
    } },
    { key = "dead", once = false, repeatCooldown = 5, cinematic = true, lines = { { "CONTROL", "아론! 응답해, 아론!" } } },
    { key = "dead_mecha", once = false, repeatCooldown = 5, cinematic = true, lines = {
        { "CONTROL", "메카 신호 소실… 아론!" },
        { "DAVID", "불량품 폐기 완료." },
    } },
}

Lines.Index = {}
for i, entry in ipairs(Lines.List) do
    Lines.Index[entry.key] = i
end

return Lines
