local Developer = {}

-- 화면 아래 짧은 안내 (Cinematic.widget의 Caption만 쓴다)
local TOAST_SECONDS = 1.6
local toast, toastTime

local function hideToast()
    if toast and toast:IsValid() then
        pcall(function() toast:RemoveFromViewport() end)
        pcall(function() toast:Destroy() end)
    end
    toast, toastTime = nil, nil
end

local function showToast(text)
    if not toast or not toast:IsValid() then
        toast = CreateWidget("Content/UI/Cinematic.widget")
        if not toast then return end
        toast:AddToViewport(70)
        for _, name in ipairs({ "Blackout", "Title", "Subtitle", "SkipHint" }) do
            local part = toast:Find(name)
            if part then part.Visible = false end
        end
    end
    local caption = toast:Find("Caption")
    if caption then
        caption.Visible = true
        caption:SetText(text)
        caption:SetTextColor(1.0, 0.75, 0.3, 1.0)
    end
    toastTime = TOAST_SECONDS
end

local function updateDeveloperShortcuts()
    if not IsKeyDown("shift") then return end

    local enabled = GetGameValue("DropZoneDevMode", 0) >= 1
    -- Shift + 0: 퀵모드 켜고 끄기 (개발자 모드와 상관없이). 스킬·무기 재사용 대기시간 없음, 이동·점령 가속 등.
    -- 재도전·새 게임에도 유지된다 (GameSession이 Setting을 읽음)
    if IsKeyPressed("0") then
        local quick = GetGameValue("DropZoneQuickMode", 0) >= 1 and 0 or 1
        SetGameValue("DropZoneQuickMode", quick)
        SetGameValue("DropZoneQuickModeSetting", quick)
        print("[DropZoneDev] quick mode " .. (quick == 1 and "ON" or "OFF"))
        showToast(quick == 1 and "퀵모드 ON" or "퀵모드 OFF")
        return
    end
    if IsKeyPressed("J") then
        if not GetActorByName("Main_WaveGateController") and not GetActorByName("Cine_ArrivalDirector") then
            return
        end
        SetGameValue("DropZoneDevMode", enabled and 0 or 1)
        if enabled then
            SetGameValue("DropZoneDevJump", 0)
            print("[DropZoneDev] OFF")
        else
            print("[DropZoneDev] ON | Shift + 3~8: Maze / Yard / Plaza / Freight / Depot / Boss | Shift + 9: 엔딩 미리보기 (보스 맵) | Shift + 0: 퀵모드")
        end
        return
    end

    if not enabled then return end
    -- 보스 맵에서 엔딩·크레딧을 바로 본다 (Story/EndingDirector.lua가 읽는다)
    if IsKeyPressed("9") and GetActorByName("StoryEnding") then
        SetGameValue("DropZoneDevEnding", 1)
        print("[DropZoneDev] ending preview")
        return
    end
    for section = 1, 6 do
        if IsKeyPressed(tostring(section + 2)) then
            if GetActorByName("Main_WaveGateController") or GetActorByName("Cine_ArrivalDirector") then
                SetGameValue("DropZoneDevJump", section)
            end
            return
        end
    end
end

local function handleDeveloperTravel()
    local section = GetGameValue("DropZoneDevJump", 0)
    if section == 0 then return false end

    SetGameValue("DropZoneDevJump", 0)
    if GetGameValue("DropZoneDevMode", 0) < 1 then return false end
    if section < 1 or section > 6 or section % 1 ~= 0 then
        print("[DropZoneDev] Jump: 1 Maze / 2 Yard / 3 Plaza / 4 Freight / 5 Depot / 6 Boss")
        return false
    end

    SetGameValue("DropZoneDevPendingSection", section)
    OpenLevel(section == 6 and "DropZoneBoss" or "DropZoneMain")
    return true
end

function Developer.Tick(dt)
    if toastTime then
        toastTime = toastTime - (dt or 0.016)
        if toastTime <= 0 or not toast or not toast:IsValid() then hideToast() end
    end
    updateDeveloperShortcuts()
    return handleDeveloperTravel()
end

return Developer
