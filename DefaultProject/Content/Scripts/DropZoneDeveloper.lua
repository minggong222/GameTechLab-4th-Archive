local Developer = {}

local function updateDeveloperShortcuts()
    if not IsKeyDown("shift") then return end

    local enabled = GetGameValue("DropZoneDevMode", 0) >= 1
    if IsKeyPressed("J") then
        if not GetActorByName("Main_WaveGateController") and not GetActorByName("Cine_ArrivalDirector") then
            return
        end
        SetGameValue("DropZoneDevMode", enabled and 0 or 1)
        if enabled then
            SetGameValue("DropZoneDevJump", 0)
            print("[DropZoneDev] OFF")
        else
            print("[DropZoneDev] ON | Shift + 3~8: Maze / Yard / Plaza / Freight / Depot / Boss")
        end
        return
    end

    if not enabled then return end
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

function Developer.Tick()
    updateDeveloperShortcuts()
    return handleDeveloperTravel()
end

return Developer
