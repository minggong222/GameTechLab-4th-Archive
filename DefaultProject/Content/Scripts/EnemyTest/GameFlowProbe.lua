-- EnemyTest 씬 전용: GameFlow 태그 액터가 받는 메시지를 로그로 확인한다.
function OnBossDead(boss)
    print("[GameFlowProbe] OnBossDead from " .. (boss and boss:IsValid() and boss.Name or "?"))
end

function OnPlayerDead(player, instigator)
    print("[GameFlowProbe] OnPlayerDead " .. (player and player:IsValid() and player.Name or "?")
        .. " by " .. (instigator and instigator:IsValid() and instigator.Name or "?"))
end
