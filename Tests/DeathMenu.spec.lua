-- Run from the project root with a Lua interpreter. No engine build is needed.
local root = "DefaultProject/Content/Scripts/"
local modules = {}
function require(name)
    if not modules[name] then modules[name] = assert(loadfile(root .. name .. ".lua"))() end
    return modules[name]
end

local values, pressed, destination, paused, cursor, pad, pawn, widget
local viewportWidth, viewportHeight = 1920, 1080
local withUITick = true
obj = { UUID = 1 }
CursorMode = { Free = "free", Locked = "locked" }
function SetGameValue(key, value) values[key] = value end
function GetGameValue(key, default) if values[key] == nil then return default end return values[key] end
function SetGamePaused(value) paused = value end
function SetCursorMode(value) cursor = value end
function OpenLevel(value) destination = value end
function IsKeyPressed(key) return pressed[key] == true end
function GetMenuGamepadState() return pad[1], pad[2], pad[3] end
function GetPlayerPawn() return pawn end
function GetViewportSize() return viewportWidth, viewportHeight end
function CreateWidget(path)
    assert(path == "Content/UI/DeathMenu.widget")
    widget = { parts = {}, valid = true }
    function widget:IsValid() return self.valid end
    function widget:Find(name)
        local part = { Visibility = 3 }
        function part:SetOffsets(...) self.offsets = { ... } end
        function part:SetTextColor(...) self.color = { ... } end
        function part:BindClick(fn) self.click = fn end
        function part:BindHover(fn) self.hover = fn end
        self.parts[name] = part
        return part
    end
    if withUITick then function widget:BindTick(fn) self.tick = fn end end
    function widget:AddToViewport(z) self.z = z end
    function widget:RemoveFromViewport() self.removed = true end
    function widget:Destroy() self.valid = false end
    return widget
end

local DeathMenu = require("UI/DeathMenu")
local function reset()
    values, pressed, destination, paused, cursor, pad = {}, {}, nil, false, "locked", {}
    widget = nil
    pawn = { UUID = 1, IsValid = function() return true end }
    viewportWidth, viewportHeight, withUITick = 1920, 1080, true
    return DeathMenu.new()
end
local function die(menu)
    values.PlayerDead = 1
    assert(not menu:Tick(0.75))
    assert(not widget and not paused and cursor == "locked", "Death animation must continue before menu opens")
    assert(not menu:Tick(0.74))
    assert(not widget, "The menu must wait for the full 1.5 seconds")
    assert(menu:Tick(0.02))
    assert(widget.z == 200 and values.DeathMenuActive == 1 and cursor == "free")
end

local menu = reset()
assert(not menu:Tick(0.016) and not widget)
values.PlayerDead = 1
pawn.UUID = 2
assert(not menu:Tick(0.016), "Unpossessed pilot must not duplicate the mech's menu")
pawn.UUID = 1
die(menu)
assert(paused and widget.tick, "UI input must tick while the game is paused")
widget.parts.RetryButton.click()
assert(not destination, "Opening frame must not restart via an accidental click")
values.DropZoneQuickModeSetting, values.DropZoneDevPendingSection = 1, 6
values.DropZoneIntroPlayed, values.DropZoneCaptured, values.BossDead = 1, 1, 1
widget.tick(0.4)
widget.parts.RetryButton.click()
assert(destination == "DropZoneMain" and not paused and cursor == "locked")
assert(values.PlayerDead == 0 and values.DropZoneIntroPlayed == 0 and values.DropZoneCaptured == 0)
assert(values.BossDead == 0 and values.DropZoneDevPendingSection == 0)
assert(values.DropZoneQuickModeSetting == 1 and values.DropZoneQuickMode == 1)
widget.parts.TitleButton.click()
assert(destination == "DropZoneMain", "Double clicks must not enqueue another level")
menu:Destroy()
assert(not widget.valid and values.DeathMenuActive == 0)
print("PASS mouse retry, state reset, duplicate travel guard, cleanup")

menu = reset()
die(menu)
widget.tick(0.4)
widget.parts.TitleButton.hover()
assert(menu.selected == 2 and widget.parts.TitleUnderline.Visibility == 3)
widget.parts.TitleButton.click()
assert(destination == "Title" and not paused and cursor == "free")
menu:Destroy()
print("PASS mouse title return and hover selection")

menu = reset()
die(menu)
assert(widget.parts.RetryAccent.Visibility == 3 and widget.parts.RetryUnderline.Visibility == 3)
assert(widget.parts.TitleAccent.Visibility == 1 and widget.parts.TitleUnderline.Visibility == 1)
local selectedColor = widget.parts.RetryLabel.color
widget.parts.TitleButton.hover()
assert(widget.parts.RetryAccent.Visibility == 1 and widget.parts.RetryUnderline.Visibility == 1)
assert(widget.parts.TitleAccent.Visibility == 3 and widget.parts.TitleUnderline.Visibility == 3)
for i = 1, 4 do assert(selectedColor[i] == widget.parts.TitleLabel.color[i]) end
menu:Destroy()
print("PASS identical accent, underline and text colors for both buttons")

menu = reset()
values.PlayerDead = 1
assert(not menu:Tick(1.0) and not widget)
values.PlayerDead = 0
assert(not menu:Tick(1.0))
die(menu)
menu:Destroy()
print("PASS death delay resets if death state clears before the menu opens")

menu = reset()
die(menu)
widget.tick(0.4)
pressed.down = true
widget.tick(0.016)
pressed = { enter = true }
widget.tick(0.016)
assert(destination == "Title")
menu:Destroy()
print("PASS keyboard navigation and confirmation")

menu = reset()
pad = { false, false, true }
die(menu)
widget.tick(0.4)
assert(not destination, "Holding A from gameplay must not instantly retry")
pad = { false, true, false }
widget.tick(0.016)
assert(menu.selected == 2)
pad = { false, false, true }
widget.tick(0.016)
assert(destination == "Title")
menu:Destroy()
print("PASS gamepad navigation, release/press confirmation, held-input guard")

menu = reset()
viewportWidth, viewportHeight = 1280, 1024
die(menu)
local art = widget.parts.Background.offsets
assert(math.abs(art[3] / art[4] - 1672 / 941) < 0.0001)
assert(art[3] >= 1080 * viewportWidth / viewportHeight and art[4] >= 1080)
local group = widget.parts.MenuGroup.offsets
assert(group[1] >= 0 and group[1] + group[3] <= 1080 * viewportWidth / viewportHeight)
viewportWidth, viewportHeight = 3440, 1440
widget.tick(0.016)
art = widget.parts.Background.offsets
assert(art[3] >= 1080 * viewportWidth / viewportHeight and art[4] >= 1080)
menu:Destroy()
print("PASS full-bleed background and separate menu layout on 5:4 and ultrawide viewports")

menu = reset()
withUITick = false
die(menu)
assert(not paused, "Old executable fallback must keep HUD input ticking")
menu:Tick(0.4)
widget.parts.RetryButton.click()
assert(destination == "DropZoneMain")
menu:Destroy()
print("PASS old executable fallback without BindTick")
