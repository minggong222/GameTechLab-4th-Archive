-- 게임 중 일시정지 메뉴. 플레이어(DropZoneFPSPlayer)에 붙는다.
-- ESC(독립 실행) / F10(PIE에서도)로 열고 닫는다. 엔진이 OnMenuKey로 넘겨준다.
-- 열려 있는 동안 월드가 멈춰 Tick이 돌지 않으므로 조작은 마우스와 메뉴 키만 받는다.

local Menu = require("UI/MenuCommon")

local WIDGET_PATH = "Content/UI/PauseMenu.widget"
local TITLE_LEVEL = "Title"

local widget, menu
local open = false
local previousCursor = nil

local function close()
    if not open then return end
    open = false
    SetGameValue("MenuCursorActive", 0)
    if widget and widget:IsValid() then widget:RemoveFromViewport() end
    SetGamePaused(false)
    SetCursorMode(previousCursor or CursorMode.Locked)
end

local function leave(action)
    -- 월드를 풀어야 맵 전환·종료가 정상 진행된다.
    open = false
    SetGameValue("MenuCursorActive", 0)
    if widget and widget:IsValid() then widget:RemoveFromViewport() end
    SetGamePaused(false)
    action()
end

local function ensureWidget()
    if widget and widget:IsValid() then return true end
    widget = CreateWidget(WIDGET_PATH)
    if not widget then
        print("[PauseMenu] 위젯을 열 수 없음: " .. WIDGET_PATH)
        return false
    end
    menu = Menu.new(widget, {
        { action = close },
        { action = function() menu:OpenSettings() end },
        { action = function() leave(function() OpenLevel(TITLE_LEVEL) end) end },
        { action = function() leave(QuitGame) end },
    }, {
        rowLayout = { x = 104, y = -217.5, step = 165, width = 825, height = 150 },
    })
    return true
end

local function openMenu()
    if open or not ensureWidget() then return end
    open = true
    previousCursor = GetCursorMode()
    menu:Reset()
    widget:AddToViewport(80)
    SetGameValue("MenuCursorActive", 1)
    SetCursorMode(CursorMode.Free)
    SetGamePaused(true)
end

function OnMenuKey(key)
    if GetGameValue("PlayerDead", 0) >= 1 or GetGameValue("DeathMenuActive", 0) >= 1 then return end
    if not open then
        openMenu()
    elseif not menu:Back() then
        close()
    end
end

function EndPlay()
    if open then
        SetGameValue("MenuCursorActive", 0)
        SetGamePaused(false)
    end
    open = false
    if widget and widget:IsValid() then
        widget:RemoveFromViewport()
        widget:Destroy()
    end
    widget, menu = nil, nil
end
