-- 시작화면. Title.scene의 UI_TitleMenu 액터에 붙는다.
-- 마우스(호버·클릭) + 키보드(W/S·↑↓ 이동, ENTER/SPACE 선택, ESC 뒤로).
-- 이어하기: 이번 실행에서 마지막으로 들어간 맵(GameValue MenuLastLevel: 1 채석장, 2 용광로)으로 간다.

local Menu = require("UI/MenuCommon")

local WIDGET_PATH = "Content/UI/TitleMenu.widget"
local FADE_IN, FADE_OUT = 0.9, 0.45
local LEVELS = { "DropZoneMain", "DropZoneBoss" }

local widget, menu, fade
local time, leaving, leaveTime, leaveTarget = 0.0, false, 0.0, nil

local function lastLevel()
    return LEVELS[math.floor(GetGameValue("MenuLastLevel", 0))]
end

local function leave(target)
    if leaving then return end
    leaving, leaveTime, leaveTarget = true, 0.0, target
end

function BeginPlay()
    SetGameValue("CinematicActive", 0)
    SetCursorMode(CursorMode.Free)

    widget = CreateWidget(WIDGET_PATH)
    if not widget then
        print("[TitleMenu] 위젯을 열 수 없음: " .. WIDGET_PATH)
        return
    end
    widget:AddToViewport(10)
    fade = widget:Find("Fade")

    menu = Menu.new(widget, {
        { action = function()
            SetGameValue("DropZoneIntroPlayed", 0) -- 새로 시작하면 강하 컷씬부터
            leave("DropZoneMain")
        end },
        { enabled = function() return lastLevel() ~= nil end, action = function() leave(lastLevel()) end },
        { action = function() menu:OpenSettings() end },
        { action = function() leave("quit") end },
    }, { hint = "W / S  이동        ENTER  선택" })
end

-- ESC: 설정 화면을 닫는다. 시작화면에서는 ESC로 꺼지지 않게 항상 소비한다.
function OnMenuKey(key)
    if menu and not leaving then menu:Back() end
end

local function pressed(...)
    for _, key in ipairs({ ... }) do
        if IsKeyPressed(key) then return true end
    end
    return false
end

function Tick(dt)
    if not menu then return end
    dt = dt or 0.0
    time = time + dt

    if leaving then
        leaveTime = leaveTime + dt
        if fade then fade.Opacity = math.min(1.0, leaveTime / FADE_OUT) end
        if leaveTime >= FADE_OUT and leaveTarget then
            local target = leaveTarget
            leaveTarget = nil
            if target == "quit" then QuitGame() else OpenLevel(target) end
        end
        return
    end

    if fade then fade.Opacity = math.max(0.0, 1.0 - time / FADE_IN) end
    if time < 0.3 then return end

    if menu.settingsOpen then return end   -- 설정 값은 마우스로 조절
    if pressed("up", "w") then menu:Move(-1) end
    if pressed("down", "s") then menu:Move(1) end
    if pressed("enter", "space") then menu:Activate() end
end

function EndPlay()
    if widget and widget:IsValid() then
        widget:RemoveFromViewport()
        widget:Destroy()
    end
    widget, menu = nil, nil
end
