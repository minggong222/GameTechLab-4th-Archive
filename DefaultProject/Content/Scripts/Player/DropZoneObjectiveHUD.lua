local Objectives = {}
local WIDGET_PATH = "Content/UI/DropZoneObjectiveHUD.widget"
local PIP_COUNT = 10

local widget
local parts

local function create()
    widget = CreateWidget(WIDGET_PATH)
    if not widget then return false end
    widget:AddToViewport(11)
    parts = {}
    for _, name in ipairs({
        "WavePanel", "WaveIntro", "WaveIntroCountdown", "WaveBackground", "WaveNumber", "WaveTotal", "EnemiesRow",
        "EnemiesDefeated", "EnemiesTotal", "EnemiesCheck", "EliteRow",
        "EliteDefeated", "EliteTotal", "EliteCheck",
    }) do
        parts[name] = assert(widget:Find(name), "Missing objective HUD widget " .. name)
    end
    for index = 1, PIP_COUNT do
        parts[index] = assert(widget:Find("WavePip" .. index))
    end
    return true
end

function Objectives.Destroy()
    if widget and widget:IsValid() then
        widget:RemoveFromViewport()
        widget:Destroy()
    end
    widget, parts = nil, nil
end

local function updateRow(prefix, defeated, total)
    parts[prefix .. "Row"].Visible = total > 0
    parts[prefix .. "Defeated"]:SetText(string.format("%d", defeated))
    parts[prefix .. "Total"]:SetText(string.format("/ %d", total))
    parts[prefix .. "Check"].Visible = total > 0 and defeated >= total
end

local function updateWave()
    local wave = GetGameValue("DropZoneWaveNumber")
    local total = GetGameValue("DropZoneTotalWaves")
    parts.WavePanel.Visible = wave > 0 and total > 0
    if wave <= 0 or total <= 0 then return end

    parts.WaveNumber:SetText(string.format("%02d", wave))
    parts.WaveTotal:SetText(string.format("/ %02d", total))
    for index = 1, PIP_COUNT do
        parts[index].Visible = index <= math.ceil(wave * PIP_COUNT / total)
    end
    local eliteTotal = GetGameValue("DropZoneWaveEliteTotal")
    parts.WaveBackground:SetOffsets(0, 0, 580, eliteTotal > 0 and 185 or 144)
    updateRow("Enemies", GetGameValue("DropZoneWaveDefeated"), GetGameValue("DropZoneWaveEnemyTotal"))
    updateRow("Elite", GetGameValue("DropZoneWaveEliteDefeated"), eliteTotal)
end

function Objectives.Update()
    if GetGameValue("DropZoneHUDActive") < 1 or GetGameValue("PlayerDead") >= 1
        or GetGameValue("CinematicActive") >= 1 then
        if parts then
            parts.WavePanel.Visible = false
            parts.WaveIntro.Visible = false
        end
        return
    end
    if (not widget or not widget:IsValid()) and not create() then return end
    local count = GetGameValue("DropZoneWaveIntroSeconds", 0)
    parts.WaveIntro.Visible = count > 0
    if count > 0 then
        parts.WaveIntroCountdown:SetText(string.format("%d", count))
    end
    updateWave()
end

return Objectives
