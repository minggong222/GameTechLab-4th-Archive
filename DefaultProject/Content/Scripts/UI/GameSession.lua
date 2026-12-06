-- 새 게임과 재도전은 같은 시작점과 초기 상태를 사용한다. 사용자 설정은 유지한다.
local RunTimer = require("UI/RunTimer")
local Session = {}

function Session.Start()
    for _, key in ipairs({
        "PlayerDead", "DeathMenuActive", "CinematicActive", "MenuCursorActive",
        "DropZoneIntroPlayed", "DropZoneTutorialPlayed", "DropZoneTutorialDone", "DropZoneTutorialEnemy",
        "DropZoneIntroHideViewModel", "DropZoneDevJump", "DropZoneDevPendingSection",
        "DropZoneCaptured", "DropZoneCapturedStarted", "MechaBoarded", "MechaBoardPrompt",
        "CaptureState", "CaptureProgress", "CaptureEnemies", "PortalLocked",
        "BossActive", "BossDead", "BossPhase", "BossHealth", "BossGroggy", "BossStunned",
        "BossShield", "BossCeilingWarning", "BossCeilingActive", "PlayerHitSequence",
    }) do
        SetGameValue(key, 0)
    end
    SetGameValue("DropZoneQuickMode", GetGameValue("DropZoneQuickModeSetting", 0))
    RunTimer.Reset()
    SetGamePaused(false)
    SetCursorMode(CursorMode.Locked)
    OpenLevel("DropZoneMain")
end

return Session
