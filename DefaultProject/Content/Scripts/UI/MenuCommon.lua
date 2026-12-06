-- 시작화면 / 일시정지 메뉴 공용 모듈 (TitleMenu.widget, PauseMenu.widget 구조를 가정).
-- 사용:
--   local Menu = require("UI/MenuCommon")
--   local menu = Menu.new(widget, { { action = fn, enabled = true }, ... })
--   menu:Move(1) / menu:Activate() / menu:Back()
-- 항목 위젯: Item{i}(버튼) 안에 Num{i}, Label{i}. 강조: RowGlow, Underline. 설정: SettingsGroup.

local Menu = {}
Menu.__index = Menu

local ROW_X, ROW_TOP, ROW_STEP, ROW_W, ROW_H = 130, -110, 104, 720, 90
local ORANGE = { 0.93, 0.55, 0.11 }
local WHITE = { 0.96, 0.94, 0.90 }
local GRAY = { 0.62, 0.62, 0.62 }
local DISABLED = { 0.34, 0.34, 0.35 }

local SENS_MIN, SENS_MAX, SENS_STEP = 0.2, 3.0, 0.1
local VOL_STEP = 0.1
local SLIDER_X, SLIDER_WIDTH = 456, 348
local SLIDER_HIT_MARGIN = 18
local SLIDER_THUMB_W, SLIDER_THUMB_H = 28.5, 40.5
local PANEL_WIDTH = 1000

local function clampFraction(value)
    return math.max(0, math.min(1, value))
end

local function sensitivityFraction(value)
    if value <= 1 then return (value - SENS_MIN) / (1 - SENS_MIN) * 0.5 end
    return 0.5 + (value - 1) / (SENS_MAX - 1) * 0.5
end

local function sensitivityAt(fraction)
    if fraction <= 0.5 then return SENS_MIN + (1 - SENS_MIN) * fraction * 2 end
    return 1 + (SENS_MAX - 1) * (fraction - 0.5) * 2
end

local function rounded(value, step)
    return math.floor(value / step + 0.5) * step
end

local function isEnabled(item)
    if type(item.enabled) == "function" then return item.enabled() end
    return item.enabled ~= false
end

local function setColor(part, c, a)
    if part and part:IsValid() then part:SetTextColor(c[1], c[2], c[3], a or 1.0) end
end

function Menu.new(widget, items, options)
    local self = setmetatable({
        widget = widget,
        items = items,
        options = options or {},
        selected = 1,
        settingsOpen = false,
        parts = {},
    }, Menu)

    for _, name in ipairs({ "MenuGroup", "SettingsGroup", "TitleLogo", "RowGlow", "Underline",
        "SensValue", "SensSlider", "SensFill", "SensThumb", "VolValue", "VolSlider", "VolFill", "VolThumb",
        "QuickModeToggle", "QuickModeCheck", "SettingsBack" }) do
        self.parts[name] = widget:Find(name)
    end

    for i, item in ipairs(items) do
        local button = widget:Find("Item" .. i)
        item.button = button
        item.num = widget:Find("Num" .. i)
        item.label = widget:Find("Label" .. i)
        item.inactiveLabel = widget:Find("InactiveLabel" .. i)
        item.selectedLabel = widget:Find("SelectedLabel" .. i)
        if button then
            button:BindHover(function()
                if not self.settingsOpen and isEnabled(item) then self:Select(i) end
            end, function() end)
            button:BindClick(function()
                if not self.settingsOpen then self:Activate(i) end
            end)
        end
    end

    -- BindClick은 호출한 함수의 스크립트 환경(_ENV)이 필요하다. 전역을 안 쓰는 지역 함수 안에서 부르면
    -- 환경이 없어 실패하므로 여기(Menu.new 본문)에서 직접 부른다.
    local settingsButtons = {
        QuickModeToggle = function()
            local enabled = GetGameValue("DropZoneQuickModeSetting", 0) >= 1
            local value = enabled and 0 or 1
            SetGameValue("DropZoneQuickModeSetting", value)
            SetGameValue("DropZoneQuickMode", value)
            self:RefreshSettings()
        end,
        SettingsBack = function() self:CloseSettings() end,
    }
    for name, fn in pairs(settingsButtons) do
        local button = self.parts[name]
        if button then button:BindClick(fn) end
    end

    local sliders = {
        SensSlider = function(fraction)
            SetMouseSensitivityScale(rounded(sensitivityAt(fraction), SENS_STEP))
        end,
        VolSlider = function(fraction)
            SetMasterVolume(rounded(fraction, VOL_STEP))
        end,
    }
    for name, setter in pairs(sliders) do
        local button = self.parts[name]
        local function change(fraction)
            if not self.settingsOpen then return end
            setter(clampFraction(fraction))
            self:RefreshSettings()
        end
        if button and button.BindSliderDrag then
            button:BindSliderDrag(function(fraction)
                local hitWidth = SLIDER_WIDTH + 2 * SLIDER_HIT_MARGIN
                change((hitWidth * fraction - SLIDER_HIT_MARGIN) / SLIDER_WIDTH)
            end)
        elseif button then
            button:BindClick(function()
                local x = GetMousePosition()
                local width, height = GetViewportSize()
                local scale = height / 1080
                if scale <= 0 then return end
                local start = width * 0.5 + (SLIDER_X - PANEL_WIDTH * 0.5) * scale
                change((x - start) / (SLIDER_WIDTH * scale))
            end)
        end
    end

    self:Reset()
    return self
end

-- 첫 번째 사용 가능한 항목을 고르고 설정 화면을 닫는다.
function Menu:Reset()
    self.settingsOpen = false
    self.selected = 1
    while self.items[self.selected] and not isEnabled(self.items[self.selected]) do
        self.selected = self.selected + 1
    end
    if not self.items[self.selected] then self.selected = 1 end
    self:ShowGroups()
    self:Refresh()
end

function Menu:Select(i)
    if self.selected == i then return end
    self.selected = i
    self:Refresh()
end

function Menu:Move(delta)
    if self.settingsOpen then return end
    local count = #self.items
    local i = self.selected
    for _ = 1, count do
        i = ((i - 1 + delta) % count) + 1
        if isEnabled(self.items[i]) then break end
    end
    self:Select(i)
end

function Menu:Activate(i)
    i = i or self.selected
    local item = self.items[i]
    if not item or not isEnabled(item) then return end
    self:Select(i)
    if item.action then item.action() end
end

-- ESC: 설정 화면이면 닫고 true. 아니면 false (호출한 쪽이 처리).
function Menu:Back()
    if self.settingsOpen then
        self:CloseSettings()
        return true
    end
    return false
end

function Menu:Refresh()
    for i, item in ipairs(self.items) do
        local enabled = isEnabled(item)
        local selected = enabled and i == self.selected
        setColor(item.num, selected and ORANGE or (enabled and GRAY or DISABLED))
        setColor(item.label, selected and WHITE or (enabled and GRAY or DISABLED))
        if item.inactiveLabel then item.inactiveLabel.Visibility = selected and 1 or 3 end
        if item.selectedLabel then item.selectedLabel.Visibility = selected and 3 or 1 end
    end
    local y = ROW_TOP + (self.selected - 1) * ROW_STEP
    local glow, underline = self.parts.RowGlow, self.parts.Underline
    local layout = self.options.rowLayout
    if glow then
        if layout then
            glow:SetOffsets(layout.x, layout.y + (self.selected - 1) * layout.step, layout.width, layout.height)
        else
            glow:SetOffsets(ROW_X, y, ROW_W + 80, ROW_H)
        end
    end
    if underline then underline:SetOffsets(ROW_X + 172, y + 82, 620, 4) end
end

function Menu:ShowGroups()
    local menuGroup, settingsGroup = self.parts.MenuGroup, self.parts.SettingsGroup
    if menuGroup then menuGroup.Visibility = self.settingsOpen and 2 or 0 end
    if settingsGroup then settingsGroup.Visibility = self.settingsOpen and 0 or 2 end
    if self.parts.TitleLogo then self.parts.TitleLogo.Visibility = self.settingsOpen and 1 or 3 end
end

function Menu:OpenSettings()
    self.settingsOpen = true
    self:ShowGroups()
    self:RefreshSettings()
end

function Menu:CloseSettings()
    if not self.settingsOpen then return end
    self.settingsOpen = false
    self:ShowGroups()
    self:Refresh()
end

local function drawSlider(parts, name, y, value, fraction)
    local label, fill, thumb = parts[name .. "Value"], parts[name .. "Fill"], parts[name .. "Thumb"]
    if label then label:SetText(value) end
    if not fill or not thumb then return end
    local width = SLIDER_WIDTH * clampFraction(fraction)
    fill:SetOffsets(SLIDER_X, y - 4.5, width, 9)
    fill.Visibility = width > 0 and 3 or 1
    thumb:SetOffsets(SLIDER_X + width - SLIDER_THUMB_W * 0.5, y - SLIDER_THUMB_H * 0.5,
        SLIDER_THUMB_W, SLIDER_THUMB_H)
end

function Menu:RefreshSettings()
    local sens, vol = GetMouseSensitivityScale(), GetMasterVolume()
    drawSlider(self.parts, "Sens", 167, string.format("%.1f", sens), sensitivityFraction(sens))
    drawSlider(self.parts, "Vol", 265, string.format("%d%%", math.floor(vol * 100 + 0.5)), vol)
    local quick = self.parts.QuickModeCheck
    if quick then
        quick.Visibility = GetGameValue("DropZoneQuickModeSetting", 0) >= 1 and 3 or 1
    end
end

return Menu
