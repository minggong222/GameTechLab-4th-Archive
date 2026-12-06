-- 이동 구간에서 조작을 하나씩 안내한다. 조작 수행 여부는 다음 구간 진입을 막지 않는다.
local Tutorial = {}
Tutorial.__index = Tutorial

local WIDGET_PATH = "Content/UI/DropZoneTutorial.widget"
local SPAWNER_NAME = "Spawner_Tutorial_Target"
local MAIN_START = FVector(12.0, -39.0, 1.05)
local SKIP_KEY = "Y"
-- 카드는 다음 카드가 올 때까지 남고, 오래 머물러도 이 시간은 보여준 뒤 사라진다
local DISPLAY_SECONDS = 14.0
-- 다음 구간에 바로 들어가도 이 시간은 현재 카드를 유지한다
local MIN_SECONDS = 4.0
local FADE_IN = 0.25
local FADE_OUT = 0.7

-- 사격장: 직선이 끝나면 투명벽이 막고 있고, 표적을 잡아야 사라진다. 표적 자리에 총이 떠오른다
local BLOCKER_NAME = "Tutorial_RangeBlocker"
local GUN_NAME = "Tutorial_M4Pickup"
local GUN_HOVER_HEIGHT = 0.62
local GUN_HIDDEN_Z = -30.0
-- 총을 줍고 무기 카드를 이만큼 보여주거나, 미로 북쪽 통로(y 50 이상)로 들어가면 튜토리얼을 끝낸다
local WEAPON_CARD_SECONDS = 6.0
local EXIT_Y = 50.0

local DESIGN_H = 1080
local EDGE_MARGIN = 30
local ON_SCREEN_LIMIT = 0.94
local AMBER = { 1.0, 0.66, 0.27 }
local GUN_YELLOW = { 1.0, 0.86, 0.1 }

local prompts = {
    -- width: 카드 배경 길이 (그라데이션이 글자 뒤까지 덮도록)
    -- 시작 직선(y -39~36): 앞쪽 절반은 이동·점프·슬라이딩, 뒤쪽 절반은 벽 타기
    { y = -45, art = "Card_Move", width = 652, height = 188 },
    { y = -2, art = "Card_WallRun", width = 760 },
    -- 직선 끝(꺾이기 직전)부터는 조건이 풀릴 때까지 카드를 붙잡아 둔다
    { y = 33, art = "Card_Combat", width = 640, target = true, holdUntil = "killed" },
    { after = "killed", art = "Card_Pickup", width = 560, gun = true, holdUntil = "pickedUp" },
    { after = "pickedUp", art = "Card_Weapon", width = 880 },
}

local PART_NAMES = {
    "TutorialPanel", "TutorialBackground", "PromptFallback", "PromptSingle", "PromptSingleKey", "PromptChord",
    "PromptChordKey", "PromptChordAlt", "PromptTitle", "PromptText",
    "TargetMarker", "TargetLabel", "TargetDistance", "TargetBrackets",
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
    local self = setmetatable({
        done = done,
        index = 0,
        remaining = 0,
        shownTime = 0,
        spawner = GetActorByName(SPAWNER_NAME),
        mainStart = GetActorByName("DropZoneMain_PlayerStart"),
        blocker = GetActorByName(BLOCKER_NAME),
        gun = GetActorByName(GUN_NAME),
    }, Tutorial)
    if self.gun then self.gunHome = self.gun.Location end
    if done then
        self:RemoveBarrier()
    elseif self.gun then
        -- 표적을 잡기 전까지 총은 땅속에 숨겨 둔다 (보이지도, 조준선에 걸리지도 않게)
        self.gun:SetVisible(false)
        self.gun.Location = FVector(self.gunHome.x, self.gunHome.y, GUN_HIDDEN_Z)
    end
    return self
end

function Tutorial:RemoveBarrier()
    if self.blocker and self.blocker:IsValid() then self.blocker:Destroy() end
    self.blocker = nil
end

local function hasPrimaryWeapon()
    return GetGameValue("PlayerHasM4", 0) >= 1 or GetGameValue("PlayerHasVector", 0) >= 1
end

-- 표적 처치 감지: 표적이 한 번 나온 뒤 살아 있는 표적이 없으면 처치로 본다
function Tutorial:UpdateTargetState()
    if self.killed then return end
    local enemy = self:FindEnemy()
    if enemy then
        self.targetSeen = true
        self.lastTargetLocation = enemy.Location
    elseif self.targetSeen then
        self.killed = true
        self:OnTargetKilled()
    end
end

function Tutorial:OnTargetKilled()
    self:RemoveBarrier()
    if self.gun and self.gun:IsValid() then
        local at = self.lastTargetLocation or self.gunHome
        self.gunAnchor = FVector(at.x, at.y, GUN_HOVER_HEIGHT)
        self.gun.Location = self.gunAnchor
        self.gun:SetVisible(true)
    end
    StartCameraShake(0.25)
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
    for _, prompt in ipairs(prompts) do
        if prompt.art then
            self.parts[prompt.art] = assert(self.widget:Find(prompt.art), "DropZoneTutorial.widget missing " .. prompt.art)
        end
    end
    self.shown = nil
    return true
end

function Tutorial:ShowPrompt(prompt)
    if not self:EnsureWidget() then return end
    local p = self.parts
    p.TutorialPanel.Visible = prompt ~= nil
    if not prompt or self.shown == prompt then return end
    if self.shown and self.shown.art then p[self.shown.art].Visible = false end
    self.shown = prompt
    p.PromptFallback.Visible = prompt.art == nil
    local width = prompt.width or 486
    local height = prompt.height or (prompt.art and 112 or 100)
    p.TutorialPanel:SetOffsets(38, -56, width, height)
    p.TutorialBackground:SetOffsets(0, 0, width, height)
    if prompt.art then
        p[prompt.art].Visible = true
        return
    end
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

-- 월드 위치를 화면 괄호(가까울수록 크게) + 거리 표시로 가리키고, 화면 밖이면 가장자리 화살표로 방향을 알린다
function Tutorial:UpdateMarker(center, name, color, worldSize, title)
    local p = self.parts
    local player = GetPlayerPawn()
    if not player or not center then return end
    local width, height = GetViewportSize()
    if width <= 0 or height <= 0 then return end
    -- UI offsets scale with viewport height, so the logical width follows the aspect ratio.
    local designWidth = DESIGN_H * width / height
    local distance = horizontalDistance(player.Location, center)
    local label = string.format("%d m", math.floor(distance + 0.5))
    local a, b, onScreen = self:Project(center, designWidth)
    if not a then return end
    if onScreen then
        -- 대상 크기에 맞춰 괄호를 키우고 줄인다 (조준해서 FOV가 줄면 커진다)
        local fov = math.rad(clamp(GetGameValue("PlayerCameraFOV", 90.0), 20.0, 120.0))
        local focal = designWidth * 0.5 / math.tan(fov * 0.5)
        local size = clamp(focal * worldSize / math.max(distance, 1.0), 30, 140)
        p.TargetBrackets:SetOffsets(a - size * 0.5, b - size * 0.5, size, size)
        p.TargetBrackets:SetImageColor(color[1], color[2], color[3], 0.95)
        p.TargetBrackets.Visible = true
        p.TargetLabel:SetText(title)
        p.TargetLabel:SetTextColor(color[1], color[2], color[3], 1.0)
        p.TargetDistance:SetText(label)
        p.TargetDistance:SetTextColor(color[1], color[2], color[3], 1.0)
        p.TargetMarker:SetOffsets(a - 100, b - size * 0.5 - 56, 200, 50)
        p.TargetMarker.Visible = true
    else
        self:ShowEdge(a, b, name .. " " .. label, color, designWidth)
    end
end

function Tutorial:UpdateTargetMarker()
    local enemy = self:FindEnemy()
    if enemy then self:UpdateMarker(enemy.Location, "표적", AMBER, 1.0, "훈련 표적") end
end

-- 떠 있는 총을 노란 괄호로 감싸 가리킨다
function Tutorial:UpdateGunMarker()
    if not self.gunAnchor or not self.gun or not self.gun:IsValid() or hasPrimaryWeapon() then return end
    self:UpdateMarker(self.gunAnchor, "무기", GUN_YELLOW, 0.55, "[E] 무기 줍기")
end

function Tutorial:Condition(name)
    if name == "killed" then return self.killed == true end
    if name == "pickedUp" then return hasPrimaryWeapon() end
    return false
end

function Tutorial:LatestPrompt(position)
    for index = #prompts, 1, -1 do
        local prompt = prompts[index]
        if prompt.after then
            if self:Condition(prompt.after) then return index end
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
    self:RemoveBarrier()
    -- 줍지 않고 끝났으면(건너뛰기 등) 총을 원래 자리에 다시 놓는다
    if self.gun and self.gun:IsValid() and not hasPrimaryWeapon() and not self.gunAnchor and self.gunHome then
        self.gun.Location = self.gunHome
        self.gun:SetVisible(true)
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

    -- 표적은 착지 직후 미리 세워 둔다. 사격장 안쪽 멀리 서 있다가 통로를 돌면 바로 보인다
    if not self.targetActivated then
        self.targetActivated = true
        SetGameValue("DropZoneTutorialEnemy", 1)
    end
    self:UpdateTargetState()

    local position = player.Location
    if self:Condition("pickedUp") then
        self.weaponTime = (self.weaponTime or 0) + dt
    end
    if (self.weaponTime or 0) >= WEAPON_CARD_SECONDS or position.y >= EXIT_Y then
        self:Finish(player, false)
        return
    end

    local index = self:LatestPrompt(position)
    local current = prompts[self.index]
    local currentDone = not current or self.remaining <= 0
        or (current.holdUntil and self:Condition(current.holdUntil))
    -- 빨리 지나가도 현재 카드를 최소 시간은 보여준 뒤 다음 카드로 넘긴다 (건너뛴 카드는 보여주지 않는다)
    if index > self.index and (currentDone or self.shownTime >= MIN_SECONDS) then
        self.index = index
        self.remaining = DISPLAY_SECONDS
        self.shownTime = 0
    else
        self.shownTime = (self.shownTime or 0) + dt
        -- 조건이 걸린 카드(사격, 줍기)는 조건이 풀릴 때까지 사라지지 않는다
        if not (current and current.holdUntil and not self:Condition(current.holdUntil)) then
            self.remaining = self.remaining - dt
        end
    end
    local prompt = prompts[self.index]
    self:ShowPrompt(self.remaining > 0 and prompt or nil)
    if self.parts and self.remaining > 0 then
        local fade = math.min(self.shownTime / FADE_IN, self.remaining / FADE_OUT, 1.0)
        self.parts.TutorialPanel.Opacity = clamp(fade, 0.0, 1.0)
    end
    self:HideMarkers()
    if self.parts then
        if prompt.target and not self.killed then self:UpdateTargetMarker() end
        if self.killed then self:UpdateGunMarker() end
    end
end

return Tutorial
