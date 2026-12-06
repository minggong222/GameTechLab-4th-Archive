-- Owned voice channel, subtitles and cue cancellation shared by gameplay and preview.
-- 씬에 무전 패널(StoryRadio, Story/RadioDirector.lua)이 있으면 자막·음성을 무전으로 보낸다 (다른 대사와 같은 모양,
-- 줄 순서도 무전 줄이 맞춘다: StoryLines의 mecha_ai_backup / mecha_ai_controls). 없으면(프리뷰 씬) 아래 자체 위젯.
local Radio = require("Story/Radio")
local Dialogue = {}
Dialogue.__index = Dialogue
local LINES = {
    backup = { id = 1, path = "Audio/MechaDialogue/PilotBackup.wav", text = "파일럿, 지원하러 왔습니다." },
    controls = { id = 2, path = "Audio/MechaDialogue/PilotControls.wav", text = "파일럿, 조종을 맡으십시오." },
}

function Dialogue.new(owner)
    SetGameValue("MechaDialogueLine", 0)
    SetGameValue("MechaDialogueSubtitle", 0)
    return setmetatable({ voice = owner:EnsureDialogueAudio(), cancelled = false }, Dialogue)
end

local function UseRadio()
    return GetGameValue("RadioOnline", 0) > 0
end

function Dialogue:Play(key)
    if self.cancelled then return end
    if UseRadio() then
        Radio.Say("mecha_ai_" .. key)
        return
    end
    if not self.voice:IsValid() then return end
    local line = assert(LINES[key])
    local duration = self.voice:PlayDialogueClip(line.path, 1.0)
    if duration <= 0 then
        print("[MechaDialogue] audio unavailable: " .. line.path)
        return
    end
    self.current, self.fade = key, nil
    if not self.widget then
        self.widget = CreateWidget("Content/UI/MechaDropSubtitle.widget")
        if self.widget then
            self.text = self.widget:Find("SubtitleText")
            self.widget:AddToViewport(110)
        end
    end
    if self.widget and self.widget:IsValid() then
        self.widget.Visible = true
        self.widget.Opacity = 1
        if self.text then self.text:SetText(line.text) end
    end
    SetGameValue("MechaDialogueLine", line.id)
    SetGameValue("MechaDialogueSubtitle", self.widget and line.id or 0)
    print("[MechaDialogue] START " .. key .. " duration=" .. duration .. " subtitle=" .. line.text)
end

function Dialogue:AfterLanding()
    if self.cancelled then return end
    -- 무전은 줄을 세우므로 바로 보낸다 (앞 줄이 끝나면 나온다)
    if UseRadio() then self:Play("controls") return end
    self.controlsDelay = 0.6
end

function Dialogue:Tick(dt)
    if self.cancelled then return end
    if self.current and (not self.voice:IsValid() or not self.voice:IsAudioPlaying()) then
        print("[MechaDialogue] END " .. self.current)
        self.current, self.fade = nil, 0.12
        SetGameValue("MechaDialogueLine", 0)
    end
    if self.fade then
        self.fade = math.max(0, self.fade - dt)
        if self.widget and self.widget:IsValid() then
            self.widget.Opacity = self.fade / 0.12
            if self.fade == 0 then self.widget.Visible = false end
        end
        if self.fade == 0 then self.fade = nil;SetGameValue("MechaDialogueSubtitle", 0) end
    end
    if self.controlsDelay then
        self.controlsDelay = self.controlsDelay - dt
        -- A slow device or longer replacement clip cannot overlap the two voices.
        if self.controlsDelay <= 0 and not self.current then
            self.controlsDelay = nil
            self:Play("controls")
        end
    end
end

function Dialogue:Shutdown()
    self.cancelled = true
    self.controlsDelay, self.current, self.fade = nil, nil, nil
    if self.voice and self.voice:IsValid() then self.voice:StopAudio() end
    if self.widget and self.widget:IsValid() then self.widget:Destroy() end
    self.widget, self.text = nil, nil
    SetGameValue("MechaDialogueLine", 0)
    SetGameValue("MechaDialogueSubtitle", 0)
end

return Dialogue
