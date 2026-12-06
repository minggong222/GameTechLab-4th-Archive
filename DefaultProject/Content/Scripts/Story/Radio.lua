-- 무전 대사 보내기. 아무 스크립트에서나:
--   local Radio = require("Story/Radio")
--   Radio.Say("cap_done")                 -- StoryLines.lua의 키
--   Radio.Say("Yard_w2_start", "wave_start") -- 키가 없으면 두 번째 키(반복 잡담)로
--
-- require는 스크립트마다 사본을 만들어서 모듈 안에 상태를 둘 수 없다. 그래서 게임 값으로 넘긴다:
--   RadioSeq 를 1 올리고, RadioLine<번호 % 32> 에 StoryLines.List 순번을 적는다.
--   씬의 StoryRadio 액터(Story/RadioDirector.lua)가 매 Tick 새 번호를 읽어 줄을 세운다.

local Lines = require("Story/StoryLines")

local Radio = {}
Radio.SLOTS = 32

function Radio.Has(key)
    return Lines.Index[key] ~= nil
end

function Radio.Say(key, fallback)
    local index = Lines.Index[key] or (fallback and Lines.Index[fallback])
    if not index then
        print("[Radio] 대사 키 없음: " .. tostring(key))
        return false
    end
    local seq = math.floor(GetGameValue("RadioSeq", 0)) + 1
    SetGameValue("RadioLine" .. (seq % Radio.SLOTS), index)
    SetGameValue("RadioSeq", seq)
    return true
end

-- 기다리는 줄과 지금 줄을 모두 지운다 (레벨 이동 직전 등)
function Radio.Clear()
    SetGameValue("RadioClearAt", math.floor(GetGameValue("RadioSeq", 0)))
end

-- 지금 무전이 나오거나 기다리는 줄이 있으면 true (RadioDirector가 적는다)
function Radio.Busy()
    return GetGameValue("RadioBusy", 0) > 0
end

return Radio
