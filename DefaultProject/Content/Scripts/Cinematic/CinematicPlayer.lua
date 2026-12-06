-- 컷씬 재생 공용 모듈. 레벨 시퀀스(카메라·페이드·레터박스)는 엔진 시퀀서가, 자막은 이 모듈이 맡는다.
-- 사용:
--   local Cinematic = require("Cinematic/CinematicPlayer")
--   local cine = Cinematic.new({ sequence = "Sequences/X.sequence", duration = 10.0, cues = { ... } })
--   BeginPlay: cine:Prepare() / Tick: cine:Tick(dt) / EndPlay: cine:Shutdown()
-- 재생 중에는 게임 값 CinematicActive = 1 → FPSCharacter / PlayerHUD / DropZoneWaveGates가 입력·HUD·웨이브를 멈춘다.
-- cue = { slot = "Title"|"Subtitle"|"Caption", text = "...", from = 초, to = 초 }
-- 대사는 cue = { radio = "StoryLines 키", from = 초 }: 그 시각에 Radio.Say로 보내 무전 자막칸(RadioDirector)에 띄운다.
--   건너뛰면 남은 무전 줄을 지운다

local Radio = require("Story/Radio")

local CinematicPlayer = {}
CinematicPlayer.__index = CinematicPlayer

local LOCK_KEY = "CinematicActive"
local WIDGET_PATH = "Content/UI/Cinematic.widget"
local FADE_TIME = 0.45
local SLOT_COLORS = {
    Title = { 1.0, 0.93, 0.8 },
    Subtitle = { 0.82, 0.86, 0.9 },
    Caption = { 0.55, 0.92, 1.0 },
    SkipHint = { 0.75, 0.78, 0.82 },
}

function CinematicPlayer.new(def)
    return setmetatable({
        def = def,
        time = 0.0,
        state = "idle",
        shown = {},
        said = {},
    }, CinematicPlayer)
end

local function cueAlpha(cue, time)
    if time < cue.from or time > cue.to then return 0.0 end
    local fadeIn = math.min(1.0, (time - cue.from) / FADE_TIME)
    local fadeOut = math.min(1.0, (cue.to - time) / FADE_TIME)
    return math.max(0.0, math.min(fadeIn, fadeOut))
end

function CinematicPlayer:SetSlot(slot, text, alpha)
    local part = self.parts and self.parts[slot]
    if not part or not part:IsValid() then return end
    if self.shown[slot] ~= text then
        part:SetText(text or "")
        self.shown[slot] = text
    end
    local c = SLOT_COLORS[slot]
    part:SetTextColor(c[1], c[2], c[3], alpha)
end

function CinematicPlayer:CreateWidget()
    self.widget = CreateWidget(WIDGET_PATH)
    if not self.widget then
        print("[Cinematic] 위젯을 열 수 없음: " .. WIDGET_PATH)
        return
    end
    self.widget:AddToViewport(60)
    self.parts = {}
    for _, name in ipairs({ "Blackout", "Title", "Subtitle", "Caption", "SkipHint" }) do
        self.parts[name] = self.widget:Find(name)
    end
    if self.parts.Blackout then self.parts.Blackout.Visible = self.def.blackoutAtStart == true end
end

-- BeginPlay에서 부른다. 시퀀스는 플레이어 컨트롤러가 준비된 첫 Tick에 시작한다.
function CinematicPlayer:Prepare()
    SetGameValue(LOCK_KEY, 1)
    self:CreateWidget()
end

function CinematicPlayer:Start()
    local options = { restore = self.def.restore ~= false }
    local ok, result = pcall(function() return PlaySequence(self.def.sequence, options) end)
    if not ok or not result then
        print("[Cinematic] 시퀀스 재생 실패: " .. tostring(self.def.sequence) .. " " .. tostring(result))
        self:Finish(true)
        return
    end
    self.sequence = result
    -- PlaySequence는 액터를 생성하고, 실제 재생은 다음 프레임 BeginPlay에서 시작한다.
    -- 카메라 컷이 적용되기 전에 암전을 해제하지 않는다.
    self.state = "starting"
    self.startWait = 0.0
    self.time = 0.0
end

function CinematicPlayer:UpdateCues()
    local best = {}
    for i, cue in ipairs(self.def.cues or {}) do
        if cue.radio then
            if not self.said[i] and self.time >= cue.from then
                self.said[i] = true
                Radio.Say(cue.radio)
            end
        end
        local alpha = cue.radio and 0.0 or cueAlpha(cue, self.time)
        if alpha > 0.0 and (not best[cue.slot] or alpha > best[cue.slot].alpha) then
            best[cue.slot] = { text = cue.text, alpha = alpha }
        end
    end
    for _, slot in ipairs({ "Title", "Subtitle", "Caption" }) do
        local entry = best[slot]
        self:SetSlot(slot, entry and entry.text or self.shown[slot], entry and entry.alpha or 0.0)
    end
    if self.def.skippable ~= false then
        local hint = math.min(1.0, math.max(0.0, (self.time - 0.6) / 0.5)) * 0.8
        if self.time > self.def.duration - 0.8 then hint = 0.0 end
        self:SetSlot("SkipHint", "SPACE  건너뛰기", hint)
    end
end

function CinematicPlayer:Tick(dt)
    if self.state == "idle" then
        self:Start()
        return
    end
    if self.state == "starting" then
        self.startWait = self.startWait + math.max(0.0, dt or 0.0)
        if IsSequencePlaying(self.sequence) then
            print("[Cinematic] 재생 시작: " .. self.def.sequence)
            self.state = "playing"
            self.time = 0.0
        elseif self.startWait >= 5.0 then
            print("[Cinematic] 재생 시작 시간 초과: " .. self.def.sequence)
            self:Finish(true)
        end
        return
    end
    if self.state ~= "playing" then return end

    self.time = self.time + (dt or 0.0)
    if self.parts and self.parts.Blackout and self.time >= (self.def.startBlackoutHold or 0.0) then
        self.parts.Blackout.Visible = false
    end
    self:UpdateCues()

    local skipped = self.def.skippable ~= false and (IsKeyPressed("space") or IsKeyPressed("enter"))
    local ended = self.time >= self.def.duration
        or (self.time > 0.2 and not IsSequencePlaying(self.sequence))
    if skipped or ended then self:Finish(skipped) end
end

-- skipped: 건너뛰기 / 실패. onFinish가 레벨을 옮기면 화면(검정)을 그대로 두고 잠금도 다음 레벨이 푼다.
function CinematicPlayer:Finish(skipped)
    if self.state == "done" then return end
    print(string.format("[Cinematic] 종료: %s (%.1fs%s)", tostring(self.def.sequence), self.time, skipped and ", 건너뜀" or ""))
    self.state = "done"
    if skipped and next(self.said) then Radio.Clear() end -- 건너뛰면 컷씬 대사가 남아 흐르지 않게
    if self.def.onFinish and self.def.onFinish(skipped) == "travel" then
        if self.parts and self.parts.Blackout then self.parts.Blackout.Visible = true end
        return
    end
    self:Shutdown()
end

-- fromEndPlay: 월드가 정리되는 중이면 시퀀스 액터는 월드가 지운다 (여기서 Destroy하지 않음)
function CinematicPlayer:Shutdown(fromEndPlay)
    self.state = "done"
    if self.sequence then
        if not fromEndPlay then
            local sequence = self.sequence
            pcall(function() StopSequence(sequence) end)
        end
        self.sequence = nil
    end
    if self.widget and self.widget:IsValid() then
        pcall(function() self.widget:RemoveFromViewport() end)
        pcall(function() self.widget:Destroy() end)
    end
    self.widget, self.parts = nil, nil
    SetGameValue(LOCK_KEY, 0)
end

return CinematicPlayer
