-- 클리어 타임 타이머. 새 게임(UI/GameSession.Start)에서 0으로 시작하고, 보스가 죽으면 멈춘다.
-- 레벨이 바뀌어도 게임 값(RunTime)으로 이어진다. 레벨의 상시 스크립트(DropZoneWaveGates, DropZoneArrivalDirector)가 Tick을 부른다.
-- 일시정지 중에는 월드 Tick이 멈추므로 시간도 멈춘다.
local RunTimer = {}

local WIDGET_PATH = "Content/UI/RunTimer.widget"
local Z_ORDER = 40
local CREAM = { 0.95, 0.90, 0.78 }

local widget, parts = nil, {}

local function Part(name)
    local p = parts[name]
    if p == nil and widget then
        p = widget:Find(name) or false
        parts[name] = p
    end
    return p or nil
end

-- 초 → "MM:SS" (한 시간이 넘으면 "H:MM:SS")
function RunTimer.Format(seconds)
    seconds = math.max(0, math.floor(seconds or 0))
    local h = math.floor(seconds / 3600)
    local m = math.floor((seconds % 3600) / 60)
    local s = seconds % 60
    if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
    return string.format("%02d:%02d", m, s)
end

-- 소수 둘째 자리까지 (스코어보드용) "MM:SS.cc"
function RunTimer.FormatPrecise(seconds)
    seconds = math.max(0, seconds or 0)
    local whole = math.floor(seconds)
    local centi = math.floor((seconds - whole) * 100)
    return RunTimer.Format(whole) .. string.format(".%02d", centi)
end

function RunTimer.Reset()
    SetGameValue("RunTime", 0)
    SetGameValue("RunTimerActive", 1)
    SetGameValue("RunCleared", 0)
    SetGameValue("RunClearTime", 0)
end

local function EnsureWidget()
    if widget and widget:IsValid() then return true end
    widget = CreateWidget(WIDGET_PATH)
    if not widget then return false end
    widget:AddToViewport(Z_ORDER)
    parts = {}
    return true
end

local function Show(text, alpha)
    if not EnsureWidget() then return end
    local time, shadow, plate = Part("Time"), Part("Shadow"), Part("Plate")
    if time then time:SetText(text) time:SetTextColor(CREAM[1], CREAM[2], CREAM[3], alpha) end
    if shadow then shadow:SetText(text) shadow:SetTextColor(0, 0, 0, 0.85 * alpha) end
    if plate then plate:SetImageColor(0.03, 0.035, 0.04, 0.55 * alpha) end
end

function RunTimer.Tick(dt)
    local active = GetGameValue("RunTimerActive", 0) >= 1
    local cleared = GetGameValue("RunCleared", 0) >= 1
    if active then
        local t = GetGameValue("RunTime", 0) + (dt or 0)
        SetGameValue("RunTime", t)
        if GetGameValue("BossDead", 0) >= 1 then
            SetGameValue("RunTimerActive", 0)
            SetGameValue("RunCleared", 1)
            SetGameValue("RunClearTime", t)
            print("[RunTimer] clear " .. RunTimer.FormatPrecise(t))
            active, cleared = false, true
        end
    end
    if not active and not cleared then return end
    -- 컷신(레터박스) 중에는 숨긴다. 시간은 계속 흐른다
    local hidden = GetGameValue("CinematicActive", 0) >= 1
    local seconds = cleared and GetGameValue("RunClearTime", 0) or GetGameValue("RunTime", 0)
    Show(RunTimer.Format(seconds), hidden and 0 or 1)
end

function RunTimer.Shutdown()
    if widget and widget:IsValid() then
        pcall(function() widget:RemoveFromViewport() end)
        pcall(function() widget:Destroy() end)
    end
    widget, parts = nil, {}
end

return RunTimer
