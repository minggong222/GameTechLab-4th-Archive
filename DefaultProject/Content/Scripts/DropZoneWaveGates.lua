local Tutorial = require("DropZoneTutorial")
local Developer = require("DropZoneDeveloper")

local stages = {
    {
        name = "Maze",
        entry = { 15, 58, 49, 105, 6 },
        startDelay = 3.0,
        waves = {{
            "Spawner_FPS_Maze_EastHall", "Spawner_FPS_Maze_NorthTurn",
            "Spawner_FPS_Maze_WestHall", "Spawner_FPS_Maze_NorthBend",
            "Spawner_FPS_Maze_UpperHall", "Spawner_FPS_Maze_UpperEnd", "Spawner_FPS_Maze_Exit",
        }},
    },
    {
        name = "Yard",
        entry = { 137, 202, 10, 75, 6 },
        developerSpawn = { 146, 39, 1.1 },
        waves = {
            { "Spawner_FPS_Yard_Center" },
            { "Spawner_FPS_Yard_Far", "Spawner_FPS_Yard_Exit" },
        },
    },
    {
        name = "Plaza",
        entry = { 159, 255, 77, 159, 16 },
        developerSpawn = { 200, 122, 11.1 },
        waves = {
            { "Spawner_FPS_PlazaLink" },
            {
                "Spawner_Capture_Bull_North", "Spawner_Capture_Bull_South", "Spawner_Capture_Bull_East",
                "Spawner_Captured_Swarm_West", "Spawner_Captured_Swarm_North",
                "Spawner_Captured_Swarm_South", "Spawner_Captured_Swarm_East",
            },
        },
    },
    {
        name = "Freight",
        entry = { 210, 314, 22, 94, 8.5 },
        developerSpawn = { 258, 52, 1.1 },
        waves = {
            { "Spawner_Sword_FreightLink", "Spawner_Sword_Freight_West" },
            { "Spawner_Sword_Freight_East", "Spawner_Sword_Freight_North" },
        },
    },
    {
        name = "Depot",
        entry = { 282, 396, 77, 168, 8.5 },
        developerSpawn = { 332, 122, 4.1 },
        waves = {
            { "Spawner_Sword_DepotLink" },
            { "Spawner_Sword_Depot_West", "Spawner_Sword_Depot_East" },
            { "Spawner_Sword_Depot_Gate" },
        },
    },
}

local quickSpawners = { "Spawner_Quick_Maze", "Spawner_Quick_Yard", "Spawner_Quick_Plaza" }
local routeDestinations = {
    { 165, 40, 0 }, { 199, 126, 10 }, { 260, 51, 0 },
    { 333, 122, 3 }, { 432, 126, 9 },
}
local extraSpawners = {
    "Spawner_Captured_Swarm_West", "Spawner_Captured_Swarm_North",
    "Spawner_Captured_Swarm_South", "Spawner_Captured_Swarm_East",
    "Spawner_Captured_PortalRamp", "Spawner_Captured_PortalRampTop", "Spawner_Captured_PortalLanding",
}

local eliteSpawners = {
    Spawner_Capture_Bull_North = true,
    Spawner_Capture_Bull_South = true,
    Spawner_Capture_Bull_East = true,
}
local pollInterval = 0.2
local betweenWaves = 1.2
local openingDuration = 1.5
local stageIndex
local waveIndex
local state
local remaining
local waveNumber
local guideRoutes
local visibleGuides
local pendingSection
local tutorial
local quickMode
local initialGuide

local function waveKey(stageNumber, waveNumber)
    local prefix = quickMode and "DropZoneQuickWave" or "DropZoneWave"
    return string.format("%s_%d_%d", prefix, stageNumber, waveNumber)
end

local function requireActor(name)
    return assert(GetActorByName(name), "DropZoneWaveGates missing actor " .. name)
end

local function showFloorGuides(guides)
    if visibleGuides == guides then
        return
    end
    for _, guide in ipairs(visibleGuides or {}) do
        guide:SetVisible(false)
    end
    visibleGuides = guides
    for _, guide in ipairs(visibleGuides or {}) do
        guide:SetVisible(true)
    end
end

local function updateFloorGuide()
    local destination = visibleGuides and visibleGuides.destination
    local player = destination and GetPlayerPawn()
    if not player then return end
    local p = player.Location
    local dx, dy = p.x - destination[1], p.y - destination[2]
    if dx * dx + dy * dy <= 25 and math.abs(p.z - destination[3]) < 4 then
        showFloorGuides()
    end
end

function BeginPlay()
    SetGameValue("DropZoneHUDActive", 0)
    SetGameValue("DropZoneBossApproachOpen", 0)
    SetGameValue("DropZoneWaveNumber", 0)
    SetGameValue("DropZoneWaveIntroSeconds", 0)
    pendingSection = GetGameValue("DropZoneDevPendingSection", 0)
    if not stages[pendingSection] then pendingSection = nil end
    quickMode = GetGameValue("DropZoneQuickMode", 0) >= 1
    for index in ipairs(quickSpawners) do
        SetGameValue(string.format("DropZoneQuickWave_%d_1", index), 0)
    end
    if quickMode then
        for _, name in ipairs(extraSpawners) do
            local spawner = GetActorByName(name)
            if spawner then spawner:Destroy() end
        end
    end
    local totalWaves = 0

    guideRoutes = {}
    visibleGuides = nil
    initialGuide = { GetActorByName("Main_HologramRoute_Approach"), destination = { 44, 52, 0 } }
    for _, guide in ipairs(initialGuide) do guide:SetVisible(false) end
    for index, stage in ipairs(stages) do
        local gateName = "Main_WaveGate_" .. stage.name
        guideRoutes[index] = {
            GetActorByName("Main_HologramRoute_" .. stage.name),
            destination = routeDestinations[index],
        }
        if index == 1 then
            local interior = GetActorByName("Main_HologramRoute_MazeInterior")
            if interior then table.insert(guideRoutes[index], interior) end
        end
        for _, guide in ipairs(guideRoutes[index]) do guide:SetVisible(false) end
        stage.door = requireActor(gateName .. "_Door")
        stage.blocker = requireActor(gateName .. "_Blocker")
        stage.closedLocation = stage.door.Location
        stage.closedScale = assert(stage.door:GetComponentRelativeScale("DefaultSceneRoot"))
        stage.spawners = {}
        for waveNumber in ipairs(stage.waves) do
            SetGameValue(string.format("DropZoneWave_%d_%d", index, waveNumber), 0)
        end
        local quickSpawner = quickSpawners[index]
        local waves = quickMode and (quickSpawner and {{ quickSpawner }} or {}) or stage.waves
        for waveNumber, names in ipairs(waves) do
            SetGameValue(waveKey(index, waveNumber), 0)
            totalWaves = totalWaves + 1
            local spawners = {}
            for index, name in ipairs(names) do
                spawners[index] = { actor = requireActor(name), elite = eliteSpawners[name] == true }
            end
            stage.spawners[waveNumber] = spawners
        end
    end
    local portalGuide = GetActorByName("Main_HologramRoute_Portal")
    if portalGuide then
        portalGuide:SetVisible(false)
        table.insert(guideRoutes[#stages], portalGuide)
    end

    stageIndex = 1
    waveIndex = 1
    state = "waiting"
    remaining = 0
    waveNumber = 0
    SetGameValue("DropZoneTotalWaves", totalWaves)
    SetGameValue("DropZoneHUDActive", 1)
    tutorial = Tutorial.new()
end

function EndPlay()
    SetGameValue("DropZoneHUDActive", 0)
    SetGameValue("DropZoneWaveIntroSeconds", 0)
    if tutorial then tutorial:Destroy() end
    tutorial = nil
end

local function enteredStage(entry)
    local player = GetPlayerPawn()
    if not player then
        return false
    end
    if not entry then
        return true
    end

    local position = player.Location
    return position.x >= entry[1] and position.x <= entry[2]
        and position.y >= entry[3] and position.y <= entry[4]
        and position.z >= -1 and position.z <= entry[5]
end

local function updateWaveStatus(spawners)
    local defeated, total, eliteDefeated, eliteTotal = 0, 0, 0, 0
    local cleared = true
    for _, spawner in ipairs(spawners) do
        local spawned, alive, planned = spawner.actor:GetEnemySpawnerWaveStatus()
        if planned <= 0 or spawned < planned or alive > 0 then
            cleared = false
        end
        local kills = math.max(0, math.min(planned, spawned - alive))
        if spawner.elite then
            eliteDefeated, eliteTotal = eliteDefeated + kills, eliteTotal + planned
        else
            defeated, total = defeated + kills, total + planned
        end
    end
    SetGameValue("DropZoneWaveDefeated", defeated)
    SetGameValue("DropZoneWaveEnemyTotal", total)
    SetGameValue("DropZoneWaveEliteDefeated", eliteDefeated)
    SetGameValue("DropZoneWaveEliteTotal", eliteTotal)
    return cleared
end

-- 스테이지에 들어갈 수 있게 되면(튜토리얼이 끝났을 때·앞 스테이지 문이 열렸을 때) 그 스테이지의 모든 웨이브 스포너를 켠다.
-- 스포너는 켜지는 순간 TotalSpawnCount만큼 한꺼번에 만든다(ActivationBurstCount): 플레이어가 도착할 때 적이 이미 서 있다.
-- 웨이브 진행(남은 적 표시·다음 웨이브·문 열기)은 그대로 웨이브 순서대로 센다.
local function prespawnStage(index)
    local stage = stages[index]
    if not stage or stage.prespawned then return end
    stage.prespawned = true
    for number in ipairs(stage.spawners) do
        SetGameValue(waveKey(index, number), 1)
    end
end

local function beginWave(stage)
    SetGameValue("DropZoneWaveIntroSeconds", 0)
    SetGameValue(waveKey(stageIndex, waveIndex), 1)
    waveNumber = waveNumber + 1
    SetGameValue("DropZoneWaveNumber", waveNumber)
    updateWaveStatus(stage.spawners[waveIndex])
    state = "fighting"
    remaining = pollInterval
end

local function startDeveloperSection()
    local player = GetPlayerPawn()
    if not player then return end

    for index = 1, pendingSection - 1 do
        local skipped = stages[index]
        skipped.door:Destroy()
        skipped.blocker:Destroy()
        waveNumber = waveNumber + #skipped.spawners
    end
    stageIndex = pendingSection
    pendingSection = nil
    SetGameValue("DropZoneDevPendingSection", 0)

    local stage = stages[stageIndex]
    prespawnStage(stageIndex)
    local spawn = stage.developerSpawn
    if spawn then
        player.Location = FVector(spawn[1], spawn[2], spawn[3])
        player.Velocity = FVector(0, 0, 0)
    end
    if #stage.spawners == 0 then
        state, remaining = "opening", openingDuration
    else
        beginWave(stage)
    end
end

local function openGate(stage)
    if remaining > 0 then
        local progress = 1 - remaining / openingDuration
        local lift = progress * progress * (3 - 2 * progress)
        local location = stage.closedLocation
        local scale = stage.closedScale
        stage.door.Location = FVector(location.x, location.y, location.z + 0.49 * scale.z * lift)
        stage.door:SetComponentRelativeScale("DefaultSceneRoot", FVector(scale.x, scale.y, scale.z * (1 - lift)))
        return
    end

    stage.door:Destroy()
    stage.blocker:Destroy()
    stageIndex = stageIndex + 1
    waveIndex = 1
    state = "waiting"
    remaining = 0
    SetGameValue("DropZoneWaveNumber", 0)
    showFloorGuides(guideRoutes[stageIndex - 1])
    if stageIndex > #stages then
        SetGameValue("DropZoneBossApproachOpen", 1)
    end
end

function Tick(dt)
    if pendingSection then
        startDeveloperSection()
        return
    end
    if Developer.Tick() then return end
    if GetGameValue("CinematicActive", 0) > 0 then
        return -- 컷씬 중에는 웨이브 진행을 멈춘다
    end
    if tutorial and not tutorial:IsDone() then
        tutorial:Tick(dt)
        if not tutorial:IsDone() then return end
    end
    updateFloorGuide()
    local stage = stages[stageIndex]
    if not stage then
        return
    end
    prespawnStage(stageIndex)

    remaining = remaining - dt
    if state == "waiting" then
        if stageIndex == 1 and initialGuide then
            showFloorGuides(initialGuide)
            initialGuide = nil
        end
        if enteredStage(stage.entry) then
            if #stage.spawners == 0 then
                state, remaining = "opening", openingDuration
            elseif stage.startDelay then
                state = "starting"
                remaining = stage.startDelay
                SetGameValue("DropZoneWaveIntroSeconds", math.ceil(remaining))
            else
                beginWave(stage)
            end
        end
    elseif state == "starting" then
        if remaining > 0 then
            SetGameValue("DropZoneWaveIntroSeconds", math.ceil(remaining))
        else
            beginWave(stage)
        end
    elseif state == "fighting" and remaining <= 0 then
        remaining = pollInterval
        if updateWaveStatus(stage.spawners[waveIndex]) then
            if waveIndex < #stage.spawners then
                waveIndex = waveIndex + 1
                state = "between"
                remaining = betweenWaves
            else
                state = "opening"
                remaining = openingDuration
            end
        end
    elseif state == "between" and remaining <= 0 then
        beginWave(stage)
    elseif state == "opening" then
        openGate(stage)
    end
end
