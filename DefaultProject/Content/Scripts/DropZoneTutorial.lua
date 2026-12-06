-- 이동 구간에서 조작을 하나씩 안내한다. 조작 수행 여부는 다음 구간 진입을 막지 않는다.
local Tutorial = {}
Tutorial.__index = Tutorial

local WIDGET_PATH = "Content/UI/DropZoneTutorial.widget"
local SPAWNER_NAME = "Spawner_Tutorial_Target"
local MAIN_START = FVector(12.0, 1.0, 1.05)
local SKIP_KEY = "Y"
local DISPLAY_SECONDS = 4.5
local COMBAT_ENTRY_X = 38.0

local DESIGN_H = 1080
local EDGE_MARGIN = 30
local ON_SCREEN_LIMIT = 0.94
local AMBER = { 1.0, 0.66, 0.27 }

local prompts = {
    { y = 0, art = "PromptMoveKeys", title = "이동", text = "앞으로 이동하세요" },
    { y = 8, key = "Space", title = "점프" },
    { y = 15, key = "Shift", title = "달리기", text = "누른 채 앞으로 이동하세요" },
    { y = 22, key = "Shift", alt = "Ctrl", title = "슬라이딩", text = "달리다가 Ctrl을 누르세요" },
    { y = 29, key = "Shift", alt = "Space", title = "벽 타기", text = "벽 옆에서 달리며 점프하세요" },
    { x = 15, art = "PromptMouseRight", title = "조준", text = "우클릭을 유지하세요", target = true },
    { x = 21, art = "PromptMouseLeft", title = "사격", text = "표적을 맞히세요", target = true },
    { x = 28, key = "R", title = "재장전" },
    { x = 31, key = "E", title = "무기 줍기", text = "주무기를 주우세요", pickup = true },
    { x = 34, key = "1 / 2", title = "무기 교체", text = "주무기와 권총을 바꾸세요" },
}

local PROMPT_ART = { "PromptMoveKeys", "PromptMouseLeft", "PromptMouseRight" }
local PART_NAMES = {
    "TutorialPanel", "PromptSingle", "PromptSingleKey", "PromptChord",
    "PromptChordKey", "PromptChordAlt", "PromptTitle", "PromptText",
    "TargetMarker", "TargetDistance", "TargetBrackets",
    "EdgeRight", "EdgeRightText", "EdgeRightChevron",
    "EdgeLeft", "EdgeLeftText", "EdgeLeftChevron",
}

local function clamp(value, lo, hi)
    return math.max(lo, math.min(hi, value))
end

local function horizontalDistance(a, b)
    local dx, dy = a.x - b.x, a.y - b.y
    return math.sqrt(dx * dx + dy * dy)
end

local function isEnemyAlive(actor)
    if not actor or not actor:IsValid() then return false end
    local ok, dead = pcall(function() return actor:SendMessage("IsDead") end)
    return not (ok and dead == true)
end

function Tutorial.new()
    local done = GetGameValue("DropZoneTutorialPlayed", 0) >= 1
        or GetGameValue("DropZoneDevPendingSection", 0) > 0
    SetGameValue("DropZoneTutorialEnemy", 0)
    SetGameValue("DropZoneTutorialDone", done and 1 or 0)
    return setmetatable({
        done = done,
        index = 0,
        remaining = 0,
        spawner = GetActorByName(SPAWNER_NAME),
        mainStart = GetActorByName("DropZoneMain_PlayerStart"),
    }, Tutorial)
end

function Tutorial:IsDone()
    return self.done
end

function Tutorial:EnsureWidget()
    if self.widget and self.widget:IsValid() then return true end
    self.widget = CreateWidget(WIDGET_PATH)
    if not self.widget then return false end
    self.widget:AddToViewport(12)
    self.parts = {}
    for _, name in ipairs(PART_NAMES) do
        self.parts[name] = assert(self.widget:Find(name), "DropZoneTutorial.widget missing " .. name)
    end
    for _, name in ipairs(PROMPT_ART) do
        self.parts[name] = assert(self.widget:Find(name), "DropZoneTutorial.widget missing " .. name)
    end
    self.shown = nil
    return true
end

function Tutorial:ShowPrompt(prompt)
    if not self:EnsureWidget() then return end
    local p = self.parts
    p.TutorialPanel.Visible = prompt ~= nil
    if not prompt or self.shown == prompt then return end
    self.shown = prompt
    for _, name in ipairs(PROMPT_ART) do p[name].Visible = prompt.art == name end
    p.PromptSingle.Visible = prompt.key ~= nil and prompt.alt == nil
    p.PromptChord.Visible = prompt.alt ~= nil
    if prompt.alt then
        p.PromptChordKey:SetText(prompt.key)
        p.PromptChordAlt:SetText(prompt.alt)
    elseif prompt.key then
        p.PromptSingleKey:SetText(prompt.key)
    end
    p.PromptTitle:SetOffsets(188, prompt.text and 15 or 30, 360, 42)
    p.PromptTitle:SetText(prompt.title)
    p.PromptText:SetText(prompt.text or "")
end

function Tutorial:HideMarkers()
    local p = self.parts
    if not p then return end
    p.TargetMarker.Visible = false
    p.TargetBrackets.Visible = false
    p.EdgeRight.Visible = false
    p.EdgeLeft.Visible = false
end

function Tutorial:Destroy()
    if self.widget and self.widget:IsValid() then
        self.widget:RemoveFromViewport()
        self.widget:Destroy()
    end
    self.widget, self.parts = nil, nil
end

function Tutorial:Project(point, designWidth)
    local x, y = ProjectObjectiveToScreen(point)
    if not x then return nil end
    local behind = false
    local player = GetPlayerPawn()
    if player then
        local forward = player:GetForwardVector()
        local location = player.Location
        behind = forward.x * (point.x - location.x) + forward.y * (point.y - location.y) < 0.0
    end
    local sx, sy = (x + 1.0) * 0.5 * designWidth, (y + 1.0) * 0.5 * DESIGN_H
    if not behind and math.abs(x) <= ON_SCREEN_LIMIT and math.abs(y) <= ON_SCREEN_LIMIT then
        return sx, sy, true
    end
    local side = x >= 0.0 and 1 or -1
    -- 뒤나 옆(투영 x가 크게 튐)이면 높이를 믿을 수 없으므로 가운데쯤에 둔다. 아래쪽 탄약·체력 HUD는 피한다
    local edgeY = (behind or math.abs(x) > 1.2) and DESIGN_H * 0.5 or clamp(sy, 200, DESIGN_H - 320)
    if side < 0 and edgeY > 375 and edgeY < 545 then edgeY = 550 end
    return side, edgeY, false
end

function Tutorial:ShowEdge(side, edgeY, label, color, designWidth)
    local p = self.parts
    local prefix = side > 0 and "EdgeRight" or "EdgeLeft"
    local x = side > 0 and designWidth - 200 - EDGE_MARGIN or EDGE_MARGIN
    p[prefix]:SetOffsets(x, edgeY - 28, 200, 56)
    p[prefix .. "Text"]:SetText(label)
    p[prefix .. "Text"]:SetTextColor(color[1], color[2], color[3], 1.0)
    p[prefix .. "Chevron"]:SetImageColor(color[1], color[2], color[3], 1.0)
    p[prefix].Visible = true
end

function Tutorial:FindEnemy()
    if isEnemyAlive(self.enemy) then return self.enemy end
    self.enemy = nil
    if not self.spawner then return nil end
    for _, actor in ipairs(FindActorsInRadius(self.spawner.Location, 6.0, "Enemy")) do
        if isEnemyAlive(actor) then
            self.enemy = actor
            break
        end
    end
    return self.enemy
end

function Tutorial:UpdateTargetMarker()
    local p = self.parts
    local player = GetPlayerPawn()
    local enemy = self:FindEnemy()
    if not player or not enemy then return end
    local width, height = GetViewportSize()
    if width <= 0 or height <= 0 then return end
    -- UI offsets scale with viewport height, so the logical width follows the aspect ratio.
    local designWidth = DESIGN_H * width / height
    local center = enemy.Location
    local distance = horizontalDistance(player.Location, center)
    local label = string.format("%d m", math.floor(distance + 0.5))
    local a, b, onScreen = self:Project(center, designWidth)
    if not a then return end
    if onScreen then
        -- 표적 크기에 맞춰 괄호를 키우고 줄인다 (조준해서 FOV가 줄면 커진다)
        local fov = math.rad(clamp(GetGameValue("PlayerCameraFOV", 90.0), 20.0, 120.0))
        local focal = designWidth * 0.5 / math.tan(fov * 0.5)
        local size = clamp(focal * 1.0 / math.max(distance, 1.0), 30, 112)
        p.TargetBrackets:SetOffsets(a - size * 0.5, b - size * 0.5, size, size)
        p.TargetBrackets:SetImageColor(AMBER[1], AMBER[2], AMBER[3], 0.92)
        p.TargetBrackets.Visible = true
        p.TargetDistance:SetText(label)
        p.TargetMarker:SetOffsets(a - 100, b - size * 0.5 - 56, 200, 50)
        p.TargetMarker.Visible = true
    else
        self:ShowEdge(a, b, "표적 " .. label, AMBER, designWidth)
    end
end

local function latestPrompt(position)
    for index = #prompts, 1, -1 do
        local prompt = prompts[index]
        if prompt.x then
            if position.y >= 35.5 and position.x >= prompt.x then return index end
        elseif position.y >= prompt.y then
            return index
        end
    end
    return 1
end

function Tutorial:Finish(player, skipped)
    if skipped then
        player:StopJumping()
        player.Location = self.mainStart and self.mainStart.Location or MAIN_START
        player.Velocity = FVector(0, 0, 0)
    end
    if self.spawner then
        local enemy = self:FindEnemy()
        if enemy then enemy:Destroy() end
        local spawned = self.spawner:GetEnemySpawnerWaveStatus()
        if spawned == 0 then self.spawner:Destroy() end
    end
    self.done = true
    SetGameValue("DropZoneTutorialEnemy", 0)
    SetGameValue("DropZoneTutorialDone", 1)
    SetGameValue("DropZoneTutorialPlayed", 1)
    self:Destroy()
end

function Tutorial:Tick(dt)
    if self.done then return end
    local player = GetPlayerPawn()
    if not player then return end
    if IsKeyPressed(SKIP_KEY) then
        self:Finish(player, true)
        return
    end
    if GetGameValue("PlayerDead", 0) >= 1 then
        self:ShowPrompt()
        self:HideMarkers()
        return
    end

    local position = player.Location
    if position.y >= 35.5 and position.x >= COMBAT_ENTRY_X then
        self:Finish(player, false)
        return
    end

    local index = latestPrompt(position)
    if index > self.index then
        self.index = index
        self.remaining = DISPLAY_SECONDS
        if prompts[index].x and not self.targetActivated then
            self.targetActivated = true
            SetGameValue("DropZoneTutorialEnemy", 1)
        end
    else
        self.remaining = self.remaining - dt
    end
    local prompt = prompts[self.index]
    local pickedUp = prompt.pickup
        and (GetGameValue("PlayerHasM4", 0) >= 1 or GetGameValue("PlayerHasVector", 0) >= 1)
    self:ShowPrompt(self.remaining > 0 and not pickedUp and prompt or nil)
    self:HideMarkers()
    if self.parts and prompt.target then self:UpdateTargetMarker() end
end

return Tutorial
