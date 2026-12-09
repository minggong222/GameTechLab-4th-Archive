-- 시작화면. Title.scene의 UI_TitleMenu 액터에 붙는다.
-- 마우스(호버·클릭) + 키보드(W/S·↑↓ 이동, ENTER/SPACE 선택, ESC 뒤로).

local Menu = require("UI/MenuCommon")
local Session = require("UI/GameSession")
local Scoreboard = require("UI/Scoreboard")

local WIDGET_PATH = "Content/UI/TitleMenu.widget"
local FADE_IN, FADE_OUT = 0.9, 0.45

local widget, menu, fade, background
local viewportWidth, viewportHeight
local time, leaving, leaveTime, leaveTarget = 0.0, false, 0.0, nil
local menuCooldown = 0.0   -- 리더보드를 닫은 Enter가 메뉴를 다시 누르지 않게

local function setMenuVisible(visible)
    local group = menu and menu.parts.MenuGroup
    if group then group.Visibility = visible and 0 or 2 end
end

local function openLeaderboard()
    if Scoreboard.IsOpen() then return end
    if Scoreboard.Open(nil, function()
        setMenuVisible(true)
        menuCooldown = 0.25
    end) then
        setMenuVisible(false)
    end
end

local function leave(target)
    if leaving then return end
    leaving, leaveTime, leaveTarget = true, 0.0, target
end

function BeginPlay()
    SetGameValue("CinematicActive", 0)

    widget = CreateWidget(WIDGET_PATH)
    if not widget then
        print("[TitleMenu] 위젯을 열 수 없음: " .. WIDGET_PATH)
        return
    end
    widget:AddToViewport(10)
    fade = widget:Find("Fade")
    background = widget:Find("Background")
    SetGameValue("MenuCursorActive", 1)
    SetCursorMode(CursorMode.Free)

    menu = Menu.new(widget, {
        { action = function()
            leave("DropZoneMain")
        end },
        { action = function() menu:OpenSettings() end },
        { action = function() openLeaderboard() end },
        { action = function() leave("quit") end },
    }, {
        rowLayout = { x = 104, y = -127, step = 94, width = 495, height = 90 },
    })
end

-- ESC: 설정 화면을 닫는다. 시작화면에서는 ESC로 꺼지지 않게 항상 소비한다.
function OnMenuKey(key)
    if Scoreboard.IsOpen() then return end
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
    local width, height = GetViewportSize()
    if background and width > 0 and height > 0 and (width ~= viewportWidth or height ~= viewportHeight) then
        viewportWidth, viewportHeight = width, height
        local aspect = 1672 / 941
        local coverHeight = math.max(1080, 1080 * width / height / aspect)
        background:SetOffsets(0, 0, coverHeight * aspect, coverHeight)
    end
    dt = dt or 0.0
    time = time + dt

    if leaving then
        leaveTime = leaveTime + dt
        if fade then fade.Opacity = math.min(1.0, leaveTime / FADE_OUT) end
        if leaveTime >= FADE_OUT and leaveTarget then
            local target = leaveTarget
            leaveTarget = nil
            if target == "quit" then QuitGame()
            elseif target == "DropZoneMain" then Session.Start()
            else OpenLevel(target) end
        end
        return
    end

    if fade then fade.Opacity = math.max(0.0, 1.0 - time / FADE_IN) end
    if Scoreboard.IsOpen() then Scoreboard.Tick(dt) return end
    if menuCooldown > 0 then menuCooldown = menuCooldown - dt return end
    if time < 0.3 then return end

    if menu.settingsOpen then return end   -- 설정 값은 마우스로 조절
    if pressed("up", "w") then menu:Move(-1) end
    if pressed("down", "s") then menu:Move(1) end
    if pressed("enter", "space") then menu:Activate() end
end

function EndPlay()
    SetGameValue("MenuCursorActive", 0)
    if widget and widget:IsValid() then
        widget:RemoveFromViewport()
        widget:Destroy()
    end
    widget, menu = nil, nil
end
