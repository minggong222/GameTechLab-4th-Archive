-- PlayerHUD에서 생성한다. 현재 조종 중인 플레이어/메카만 사망 메뉴를 소유한다.
local Session = require("UI/GameSession")
local DeathMenu = {}
DeathMenu.__index = DeathMenu
local IMAGE_WIDTH, IMAGE_HEIGHT = 1920, 1080
local MENU_WIDTH, MENU_HEIGHT = 1320, 1064
local INPUT_DELAY = 0.35
local DEATH_SCREEN_DELAY = 1.5 -- 사망 연출 후 메뉴가 나타날 때까지의 시간(초).

function DeathMenu.new()
    return setmetatable({ selected = 1, elapsed = 0, deathElapsed = 0,
        open = false, leaving = false, parts = {} }, DeathMenu)
end

function DeathMenu:Select(index)
    self.selected = index
    for i, prefix in ipairs({ "Retry", "Title" }) do
        local selected = index == i
        self.parts[prefix .. "Selection"].Visibility = selected and 3 or 1
        self.parts[prefix .. "SelectedLabel"].Visibility = selected and 3 or 1
        self.parts[prefix .. "InactiveLabel"].Visibility = selected and 1 or 3
    end
end

function DeathMenu:Leave(index)
    if not self.open or self.leaving or self.elapsed < INPUT_DELAY then return end
    self.leaving = true
    SetGameValue("DeathMenuActive", 0)
    SetGameValue("MenuCursorActive", 0)
    self.widget:RemoveFromViewport()
    SetGamePaused(false)
    if index == 1 then
        Session.Start()
    else
        SetCursorMode(CursorMode.Free)
        OpenLevel("Title")
    end
end

function DeathMenu:Layout()
    local width, height = GetViewportSize()
    if width <= 0 or height <= 0 then return end
    local designWidth = 1080 * width / height
    -- 배경은 cover로 확대해 빈 띠를 없앤다. 메뉴는 별도 좌표를 써서 배경 크롭에 잘리지 않는다.
    local artWidth = math.max(designWidth, 1080 * IMAGE_WIDTH / IMAGE_HEIGHT)
    local artHeight = artWidth * IMAGE_HEIGHT / IMAGE_WIDTH
    self.parts.Background:SetOffsets(-artWidth * 0.5, -artHeight * 0.5, artWidth, artHeight)
    local left = math.min(180, designWidth * 0.10)
    local scale = math.min(0.625, (designWidth - left * 2) / MENU_WIDTH)
    local menuHeight = MENU_HEIGHT * scale
    self.parts.MenuGroup:SetOffsets(left, (1080 - menuHeight) * 0.5, MENU_WIDTH * scale, menuHeight)
end

local function gamepad()
    if type(GetMenuGamepadState) == "function" then return GetMenuGamepadState() end
    return false, false, false
end

function DeathMenu:Update(dt)
    if not self.open or self.leaving then return end
    self.elapsed = self.elapsed + math.max(0, dt or 0)
    self:Layout()
    local up, down, accept = gamepad()
    local previous = self.pad or {}
    -- 사망 직전부터 누르고 있던 점프/A/사격 입력으로 바로 재시작하지 않는다.
    if self.elapsed >= INPUT_DELAY then
        if IsKeyPressed("up") or IsKeyPressed("w") or (up and not previous[1]) then self:Select(1) end
        if IsKeyPressed("down") or IsKeyPressed("s") or (down and not previous[2]) then self:Select(2) end
        if IsKeyPressed("enter") or IsKeyPressed("space") or (accept and not previous[3]) then
            self:Leave(self.selected)
        end
    end
    self.pad = { up, down, accept }
end

function DeathMenu:Open()
    self.widget = CreateWidget("Content/UI/DeathMenu.widget")
    if not self.widget then
        print("[DeathMenu] Content/UI/DeathMenu.widget를 열 수 없습니다.")
        return false
    end
    for _, name in ipairs({ "Background", "MenuGroup", "RetryButton", "TitleButton",
        "RetrySelection", "RetrySelectedLabel", "RetryInactiveLabel",
        "TitleSelection", "TitleSelectedLabel", "TitleInactiveLabel" }) do
        self.parts[name] = self.widget:Find(name)
    end
    self.open, self.leaving, self.elapsed = true, false, 0
    self.pad = { gamepad() }
    self:Select(1)
    self:Layout()
    self.parts.RetryButton:BindClick(function() self:Leave(1) end)
    self.parts.TitleButton:BindClick(function() self:Leave(2) end)
    self.parts.RetryButton:BindHover(function() self:Select(1) end)
    self.parts.TitleButton:BindHover(function() self:Select(2) end)
    -- 구 실행 파일에서는 HUD Tick으로 처리한다. BindTick 지원 시 월드만 멈추고 UI는 계속 입력받는다.
    local ok, bindTick = pcall(function() return self.widget.BindTick end)
    self.uiTick = ok and type(bindTick) == "function"
    if self.uiTick then self.widget:BindTick(function(dt) self:Update(dt) end) end
    self.widget:AddToViewport(200)
    SetGameValue("DeathMenuActive", 1)
    SetGameValue("MenuCursorActive", 1)
    SetCursorMode(CursorMode.Free)
    if self.uiTick then SetGamePaused(true) end
    return true
end

function DeathMenu:Tick(dt)
    if not self.open then
        local pawn = GetPlayerPawn()
        local dead = GetGameValue("PlayerDead", 0) >= 1
        if dead and pawn and pawn:IsValid() and pawn.UUID == obj.UUID then
            self.deathElapsed = self.deathElapsed + math.max(0, dt or 0)
            if self.deathElapsed < DEATH_SCREEN_DELAY then return false end
            if self:Open() then return true end
        else
            self.deathElapsed = 0
        end
    end
    if self.open and not self.uiTick then self:Update(dt) end
    return self.open
end

function DeathMenu:Destroy()
    if self.open then
        SetGameValue("DeathMenuActive", 0)
        SetGameValue("MenuCursorActive", 0)
        if self.uiTick then SetGamePaused(false) end
    end
    if self.widget and self.widget:IsValid() then
        self.widget:RemoveFromViewport()
        self.widget:Destroy()
    end
    self.widget, self.parts, self.open, self.deathElapsed = nil, {}, false, 0
end

return DeathMenu
