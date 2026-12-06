-- Shield ASC owner. Health is never duplicated in the C++ presentation actor.
-- Only the boss's validated melee/shot routing calls OnBossShieldHit.
local AbilitySystem = require("GAS/AbilitySystem")
local Combat = require("GAS/Combat")
local Core = require("Enemy/EnemyCore")
local asc
local attacks = {}
function BeginPlay()
    local args = GetSpawnArgs() or {}
    local health = args.maxHealth or 1
    asc = AbilitySystem.New(obj, { name = "GolemShieldDome", attributeSet = Combat.Set,
        values = { MaxHealth = health, Health = health } })
end
function OnBossShieldHit(damage, attacker, direction, position, ranged, attackId)
    if not asc or asc:HasTag("State.Dead") then return true end
    local source = attacker and attacker:IsValid() and AbilitySystem.Find(attacker)
    local key = source and attackId and attackId ~= 0 and (tostring(attacker.UUID) .. ":" .. tostring(attackId))
    if key and attacks[key] then return true end
    if key then attacks[key] = true end
    local swordWave = ranged == true and source and source.mechaStaggerable
    if swordWave and type(damage) == "number" and damage > 0 and damage < math.huge then
        Combat.ApplyDamage(attacker, obj, damage, direction, position)
    end
    Core.SpawnFx(swordWave and "Particles/EnemyDroneImpact.particle" or "Particles/BulletHitMech.particle",
        position or obj.Location, direction, 0.7)
    Core.PlaySound("Sounds/Weapons_Rifle_Noise-Exterior-Close_01.WAV", position or obj.Location,
        swordWave and 0.8 or 0.45, swordWave and 1.3 or 1.8)
    obj:FlashBossShieldDome()
    print(string.format("[GolemShield] %s hp %.2f/%.2f", swordWave and "wave" or "deflect",
        asc:Get("Health"), asc:Get("MaxHealth")))
    return true
end
Combat.InstallMessages(function() return asc end)
function Tick(dt) if asc then asc:Tick(dt) end end
