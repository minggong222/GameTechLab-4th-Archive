-- 클리어 타임 스코어보드. 엔딩(Story/EndingDirector.lua)이 끝나면 연다.
--   1) 이름 입력: 한글·영문·숫자·Space (IME 문자 입력), Backspace 지우기, Enter 저장 (최대 NAME_MAX자)
--   2) 순위표: 클리어 타임이 짧은 순 상위 10개, 방금 기록은 주황색. Enter / Space로 닫는다
-- 저장: Build/Saved/Scoreboard.txt (LoadScoreboard / SaveScoreboard 바인딩). 한 줄에 "이름\t초"
local RunTimer = require("UI/RunTimer")

local Scoreboard = {}

local WIDGET_PATH = "Content/UI/Scoreboard.widget"
local Z_ORDER = 80
local NAME_MAX = 12
local ROWS = 10

local CREAM = { 0.95, 0.90, 0.78 }
local GREY = { 0.68, 0.74, 0.78 }
local ORANGE = { 1.0, 0.62, 0.13 }
local CYAN = { 0.42, 0.88, 1.0 }

local KEYS = {}
for c in ("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"):gmatch(".") do KEYS[#KEYS + 1] = c end

-- UTF-8 글자 단위 처리 (한글은 3바이트)
local UTF8_CHAR = "[\1-\127\194-\244][\128-\191]*"
local function CharCount(s)
    local n = 0
    for _ in s:gmatch(UTF8_CHAR) do n = n + 1 end
    return n
end
local function DropLastChar(s)
    local last = 0
    for start in s:gmatch("()" .. UTF8_CHAR) do last = start end
    return last > 0 and s:sub(1, last - 1) or s
end
local hasTextInput = type(GetTypedText) == "function"

local widget, parts = nil, {}
local phase = nil          -- nil(닫힘) / "entry" / "board"
local name, clearTime = "", 0
local records, newIndex = {}, nil
local blink, inputDelay = 0, 0
local onClose = nil

local function Part(n)
    local p = parts[n]
    if p == nil and widget then
        p = widget:Find(n) or false
        parts[n] = p
    end
    return p or nil
end
local function SetText(n, v) local p = Part(n) if p then p:SetText(v) end end
local function Txt(n, c, a) local p = Part(n) if p then p:SetTextColor(c[1], c[2], c[3], a or 1) end end
local function Img(n, r, g, b, a) local p = Part(n) if p then p:SetImageColor(r, g, b, a) end end

local function Load()
    local list = {}
    local ok, text = pcall(LoadScoreboard)
    if ok and type(text) == "string" then
        for line in text:gmatch("[^\r\n]+") do
            local n, t = line:match("^(.-)\t([%d%.]+)$")
            if n and t then list[#list + 1] = { name = n, time = tonumber(t) } end
        end
    end
    table.sort(list, function(a, b) return a.time < b.time end)
    return list
end

local function Save(list)
    local lines = {}
    for _, r in ipairs(list) do lines[#lines + 1] = string.format("%s\t%.3f", r.name, r.time) end
    local ok, saved = pcall(SaveScoreboard, table.concat(lines, "\n") .. "\n")
    if not ok or not saved then print("[Scoreboard] 저장 실패") end
end

local function DrawRows()
    for i = 0, ROWS - 1 do
        local r = records[i + 1]
        local mine = newIndex == i + 1
        local color = mine and ORANGE or (i < 3 and CREAM or GREY)
        SetText("Rank" .. i, r and tostring(i + 1) or "")
        SetText("Name" .. i, r and r.name or "")
        SetText("Time" .. i, r and RunTimer.FormatPrecise(r.time) or "")
        Txt("Rank" .. i, mine and ORANGE or GREY)
        Txt("Name" .. i, color)
        Txt("Time" .. i, color)
    end
end

local function ShowEntry()
    SetText("Header", "MISSION CLEAR")
    SetText("ClearTime", "CLEAR TIME  " .. RunTimer.FormatPrecise(clearTime))
    SetText("Prompt", "이름을 입력하세요")
    SetText("Hint", "한글 · 영문 · 숫자 입력 (한/영 전환)   |   Backspace 지우기   |   Enter 저장")
    Img("EntryBox", 0.12, 0.14, 0.16, 0.95)
    DrawRows()
end

local function ShowBoard()
    SetText("Header", "SCOREBOARD")
    SetText("Prompt", newIndex and string.format("%d위 기록 저장 완료", newIndex) or "클리어 타임 순위")
    SetText("Entry", "")
    Img("EntryBox", 0, 0, 0, 0)
    SetText("Hint", "Enter / Space  계속")
    DrawRows()
end

-- 열기. time이 nil이면 기록 없이 순위표만 본다. close는 닫을 때 부른다
function Scoreboard.Open(time, close)
    widget = CreateWidget(WIDGET_PATH)
    if not widget then
        print("[Scoreboard] 위젯을 열 수 없음: " .. WIDGET_PATH)
        if close then close() end
        return false
    end
    widget:AddToViewport(Z_ORDER)
    parts = {}
    onClose = close
    records, newIndex = Load(), nil
    name, blink, inputDelay = "", 0, 0.35   -- 엔딩에서 누르던 키가 바로 들어가지 않게
    Txt("ClearTime", CYAN)
    if time and time > 0 then
        clearTime = time
        phase = "entry"
        ShowEntry()
    else
        SetText("ClearTime", "")
        phase = "board"
        ShowBoard()
    end
    return true
end

function Scoreboard.IsOpen() return phase ~= nil end

local function Close()
    phase = nil
    if widget and widget:IsValid() then
        pcall(function() widget:RemoveFromViewport() end)
        pcall(function() widget:Destroy() end)
    end
    widget, parts = nil, {}
    local fn = onClose
    onClose = nil
    if fn then fn() end
end

local function Submit()
    local final = name:gsub("^%s+", ""):gsub("%s+$", "")
    if final == "" then final = "PILOT" end
    local entry = { name = final, time = clearTime }
    records[#records + 1] = entry
    table.sort(records, function(a, b) return a.time < b.time end)
    for i, r in ipairs(records) do if r == entry then newIndex = i break end end
    Save(records)
    print(string.format("[Scoreboard] %s %s (%d위)", final, RunTimer.FormatPrecise(clearTime), newIndex or 0))
    -- 10위 밖이면 마지막 줄에 자기 기록을 보여 준다
    if newIndex and newIndex > ROWS then
        local shown = {}
        for i = 1, ROWS - 1 do shown[i] = records[i] end
        shown[ROWS] = entry
        records = shown
        newIndex = ROWS
    end
    phase = "board"
    inputDelay = 0.25
    ShowBoard()
end

function Scoreboard.Tick(dt)
    if not phase then return end
    if not widget or not widget:IsValid() then phase = nil return end
    dt = dt or 0
    blink = blink + dt
    if inputDelay > 0 then inputDelay = inputDelay - dt return end

    if phase == "entry" then
        local composing = ""
        if hasTextInput then
            -- 이번 프레임에 입력된 문자 (한글 완성 글자 포함). 탭 같은 제어 문자는 엔진에서 이미 걸러진다
            for ch in GetTypedText():gmatch(UTF8_CHAR) do
                if CharCount(name) >= NAME_MAX then break end
                if ch ~= " " or name ~= "" then name = name .. ch end
            end
            composing = GetImeComposition() or ""
        elseif #name < NAME_MAX then
            for _, k in ipairs(KEYS) do
                if IsKeyPressed(k) then name = name .. k end
            end
            if IsKeyPressed("space") and #name > 0 then name = name .. " " end
        end
        -- 조합 중일 때 Backspace / Enter는 IME가 처리한다
        if composing == "" and IsKeyPressed("backspace") and #name > 0 then name = DropLastChar(name) end
        local cursor = (blink % 1.0) < 0.55 and "_" or " "
        SetText("Entry", name .. composing .. (composing == "" and cursor or ""))
        if composing == "" and IsKeyPressed("enter") then Submit() end
        return
    end

    if IsKeyPressed("enter") or IsKeyPressed("space") or IsKeyPressed("escape") then Close() end
end

return Scoreboard
