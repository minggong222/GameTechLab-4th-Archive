# Lua GAS (Gameplay Ability System) 가이드

> **AI 에이전트·팀원 필독.** `DefaultProject/Content/Scripts`의 전투 로직(체력, 데미지, 경직, 공격, 스킬, 버프)은 전부 이 Lua GAS 위에서 돈다.
> 전투 관련 스크립트를 새로 만들거나 고치기 전에 이 문서를 끝까지 읽는다. 언리얼 GAS 구조를 Lua로 옮긴 것이고, C++ 엔진 쪽은 손대지 않았다.

---

## 1. 무엇이 바뀌었나 (이전 방식 → 지금)

| 이전 | 지금 |
|---|---|
| 스크립트마다 `local health`, `dead`, `invulnerable`, `stunTimer` 같은 지역 변수 | **ASC(AbilitySystem)** 의 어트리뷰트(`Health`, `MaxHealth` …)와 태그(`State.Dead`, `State.Stunned` …) |
| `target:SendMessage("OnDamage", amount, instigator, dir)` 를 직접 보냄 | **`Combat.ApplyDamage(instigator, target, amount, dir)`** (내부에서 `GE_Damage` 이펙트 적용). 예전 메시지도 계속 동작 |
| 두뇌 스크립트 안의 상태 머신(`"windup"`, `"recover"` …)으로 공격 처리 | 공격·패턴 하나하나가 **Ability** (`Ability.Define`) |
| 쿨다운 타이머 변수 | 쿨다운 **이펙트** + `Cooldown.*` 태그 |
| 경직 = `stunTimer` | `GE_Stun` 이펙트 → `State.Stunned` 태그. 이 태그가 붙으면 `cancelOnTags`에 이 태그가 있는 어빌리티가 저절로 취소 |
| 보스 2페이즈 = `phase == 2` 분기 + 배율 계산 | 무한 이펙트 `GE_BossPhase2` (Boss.Phase2 태그 + 어트리뷰트 배율) |
| `PlayerMeleeBridge.lua` = 클릭 타이머 | `Ability.Attack.Melee` 어빌리티를 플레이어 ASC에 주고 클릭 때 `TryActivate` |

씬 파일(`.scene`)의 스크립트 경로는 그대로다. 파일 이름도 바뀌지 않았다.

---

## 2. 파일 구성

```
Scripts/GAS/
  Tags.lua           계층 태그 컨테이너 (개수를 센다)
  Attributes.lua     어트리뷰트 셋 정의(Define/Extend)와 인스턴스 (Base/Current, Modifier, min/max)
  Effect.lua         이펙트 정의 (Instant / Duration / Infinite) 와 크기(magnitude) 계산
  Ability.lua        어빌리티 정의와 실행 중 인스턴스 (Delay, Commit, OwnedTag …)
  AbilitySystem.lua  ASC 본체. 이펙트 적용·Tick·어빌리티 발동·이벤트·큐
  Combat.lua         전투 공통: Combat.Set(어트리뷰트), GE_Damage/GE_Heal/GE_Stun/GE_Invulnerable/GE_Recover,
                     ApplyDamage/Heal/IsAlive, InstallMessages
Scripts/Enemy/EnemyCore.lua   적 공통: Core.Setup이 ASC를 만든다. 이동·예고 데칼·지면 발사체 도구
Scripts/Enemy/MeleeBrain.lua  근접 적 두뇌 (Ability.Attack.Melee)
Scripts/Enemy/RangedBrain.lua 원거리 적 두뇌 (Ability.Attack.Ranged)
Scripts/Enemy/BossRobot.lua   보스 (Ability.Boss.*)
Scripts/Player/PlayerHealth.lua      플레이어 ASC 주인
Scripts/Player/PlayerMeleeBridge.lua 플레이어 근접 공격 어빌리티
Scripts/Player/FPSCharacter.lua      FPS 사격. WeaponTrace로 맞은 "Enemy"에 Combat.ApplyDamage
Scripts/Player/PlayerHUD.lua         체력·탄약 HUD (게임 값만 읽는다)
```

각 파일 맨 위 주석에 API가 자세히 적혀 있다. 이 문서는 전체 그림과 규칙이다.

---

## 3. 엔진 Lua 환경에서 꼭 알아야 할 것

1. **`require`는 부른 스크립트의 environment에서 실행되고 그 environment에 캐시된다.**
   - 모듈의 지역 변수는 *스크립트(ScriptComponent)마다* 따로 생긴다. 같은 액터라도 스크립트가 다르면 다른 사본이다.
   - 모듈 안에서 `function Foo() end` 처럼 전역을 정의하면 부른 스크립트의 전역(=메시지 핸들러)이 된다. `Combat.InstallMessages`, `Core.InstallMessages`가 이걸 이용한다.
2. **모든 스크립트가 Lua 상태 하나를 같이 쓴다.** 그래서 `SendMessage`로 테이블(ASC 자체)을 주고받아 바로 메서드를 부를 수 있다.
3. **ASC는 액터마다 정확히 하나, "주인" 스크립트가 만든다.** 같은 액터의 다른 스크립트나 다른 액터는 `AbilitySystem.Find(actor)`(= `actor:SendMessage("GetAbilitySystem")`)로 찾는다.
   - 주인: 플레이어는 `PlayerHealth.lua`, 적은 두뇌 스크립트(`Core.Setup` 안에서 생성).
   - 리셋(`OnReload`)하면 ASC가 새로 만들어진다. 다른 스크립트는 ASC를 오래 붙잡지 말고 매번 `Find`하거나, 바뀌었는지 확인한다 (`PlayerMeleeBridge.lua`의 `Bind()` 참고).
4. **정의 테이블(이펙트·어빌리티)도 environment마다 사본이다.** 그래서 같은 이펙트인지는 **`name` 문자열로 판단한다.** 이펙트·어빌리티 `name`은 프로젝트 전체에서 겹치지 않게 짓는다.
5. 엔진 C 함수를 `pcall`에 직접 넘기지 말고 `pcall(function() ... end)`로 감싼다 (엔진이 호출한 쪽 environment로 액터를 찾기 때문).

---

## 4. 데미지 규약

```lua
local Combat = require("GAS/Combat")
Combat.ApplyDamage(instigator, target, amount, direction, hitPoint)  -- 들어갔으면 true. hitPoint(선택)는 맞은 월드 위치
Combat.Heal(target, amount, instigator)
Combat.IsAlive(actor)
-- 범위 공격 (바닥 원기둥 판정, 예고 데칼과 일치)
local Core = require("Enemy/EnemyCore")
Core.DamageInRadius(center, radius, "Enemy", amount, obj)  -- 맞은 액터 목록
```

- 대상에 ASC가 있으면 `GE_Damage`를 적용하고, 없으면 예전 `OnDamage` 메시지로 대신 보낸다.
- 데미지 크기 = `amount` × 시전자의 `AttackPower` (시전자 ASC가 없으면 ×1).
- 대상이 `State.Dead` 또는 `State.Invulnerable`이면 막힌다(false).
- 들어가면 대상 ASC에서 `Damaged(amount, spec)` 이벤트가 나가고, 체력이 0이 되면 `State.Dead` 태그가 붙으며 `Died(spec)` 이벤트가 나간다.
  - `spec.instigator`: 때린 액터, `spec.context.direction`: 밀 방향, `spec.context.hitPoint`: 맞은 위치(없을 수 있음), `spec.source`: 시전자 ASC(없을 수 있음)
- 적 설정 `hitParticle`이 있으면 피해를 받을 때마다 `hitPoint`(없으면 몸 가운데)에 그 파티클을 띄운다 (EnemyCore). 적마다 `Particles/BulletHit*.particle`을 쓴다. 맞은 자리는 몸 속 뼈 바디라서, 때린 쪽으로 `hitParticleOffset`(0.4m)만큼, 그리고 최소한 캡슐 바깥까지 꺼내서 띄운다 (메시에 가려지지 않게).
- 예전 메시지 호환 (`Combat.InstallMessages`가 등록):
  - `OnDamage(amount, instigator, direction)` → GE_Damage, `IsDead()` → State.Dead, `Heal(amount)` → GE_Heal, `GetAbilitySystem()` → ASC
  - 적은 `Core.InstallMessages()`가 위 4개 + `OnHit(other)`(기존 C++ 총알 → 피해)를 등록한다.
- 게임 값 신호는 이전과 같다: `PlayerHealth/PlayerMaxHealth/PlayerDead`, `EnemyKilled`, `BossActive/BossHealth/BossPhase/BossDead`, GameFlow 태그 액터에 `OnPlayerDead`/`OnBossDead`.

---

## 5. 태그 목록

새 태그를 만들면 `GAS/Tags.lua` 맨 위 목록과 이 표에 추가한다. 부모로 물으면 자식도 걸린다 (`HasTag("State")`).

| 태그 | 의미 |
|---|---|
| `State.Dead` | 죽음. 피해·회복·대부분의 어빌리티를 막음 |
| `State.Invulnerable` | 무적. 피해를 막음 (플레이어 피격 직후, 보스 등장·전환 연출) |
| `State.Stunned` | 경직 (`GE_Stun`). 이동·발동을 막고 `cancelOnTags`로 공격을 끊음 |
| `State.SuperArmor` | 경직 면역 (`GE_Stun`이 안 걸림). 보스 돌진 중 |
| `State.Recovering` | 공격이 끊긴 뒤/패턴 뒤 잠시 멈춤 (`GE_Recover`) |
| `State.Attacking` | 공격 어빌리티가 도는 동안 (activationOwnedTags) |
| `Ability.Attack.Melee` / `Ability.Attack.Ranged` | 근접/원거리 공격 어빌리티 (플레이어·적 공용 이름) |
| `Ability.Boss.Intro` / `Ability.Boss.PhaseShift` | 보스 등장 / 2페이즈 전환 |
| `Ability.Boss.Pattern.Slam` / `.Charge` / `.Barrage` | 보스 패턴 (전환 때 `Ability.Boss.Pattern`으로 한 번에 취소) |
| `Cooldown.<어빌리티 name>` | 어빌리티 쿨다운 (자동 생성. 예: `Cooldown.PlayerMelee`, `Cooldown.EnemyMelee`) |
| `Cooldown.Boss.Pattern` | 보스 패턴 사이 간격 |
| `Boss.Phase2` | 보스 2페이즈 (`GE_BossPhase2`) |
| `Effect.Damage` / `Effect.Heal` / `Effect.Cooldown` | 이펙트 분류(assetTags) |
| `Cue.Hit` / `Cue.Heal` | 연출 큐 |

---

## 6. 어트리뷰트 (`Combat.Set`)

| 이름 | 기본 | 설명 |
|---|---|---|
| `MaxHealth` | 10 | min 1 |
| `Health` | 10 | 0 ~ MaxHealth |
| `AttackPower` | 1 | 주는 데미지 배율 |
| `MoveSpeed` | 400 | cm/s. 적은 바뀔 때마다 `SetMaxWalkSpeed`에 반영 (EnemyCore) |
| `Poise` | 0 | 경직 저항. 누적 피해가 이 값을 **넘으면** 경직 |
| `Damage` | meta | 받는 피해. Instant 이펙트로만 넣는다 → PostExecute가 Health를 깎음 |
| `Healing` | meta | 받는 회복 |

보스는 `Attributes.Extend(Combat.Set, { WindupScale, CooldownScale })`로 확장한 셋을 쓴다. 새 어트리뷰트가 필요하면 이렇게 확장하고 `Core.Setup`의 `attributeSet`/`attributes` 옵션으로 넘긴다.

---

## 7. 자주 하는 작업

### 7-1. 새 일반 적 추가
대부분은 두뇌에 설정만 넘기면 된다 (예: `Enemy/MeleeSpider.lua`).
```lua
require("Enemy/MeleeBrain")({ maxHealth = 4, damage = 1, windup = 0.8, cooldown = 1.1,
    swingParticle = "Particles/X.particle", poise = 0, attackPower = 1 })
```
`maxHealth/walkSpeed/poise/attackPower`는 각각 `MaxHealth·Health/MoveSpeed/Poise/AttackPower` 어트리뷰트의 초기값이 된다. `SpawnActor(..., { args = {...} })`의 args가 그 위를 덮는다.

### 7-2. 새 어빌리티(공격·스킬) 추가
```lua
local Ability = require("GAS/Ability")
local Spin = Ability.Define({
    name = "PlayerSpin",                       -- 프로젝트 전체에서 고유
    tags = { "Ability.Attack.Spin" },
    activationBlocked = { "State.Dead", "State.Stunned" },
    activationOwnedTags = { "State.Attacking" },
    cancelOnTags = { "State.Stunned", "State.Dead" },  -- 맞으면 끊기는 공격이면
    cooldown = 3.0,                            -- 숫자 또는 function(self) → 초
    autoCommit = true,                         -- false면 원하는 순간 self:Commit() (예: 타격 순간부터 쿨다운)
    OnActivate = function(self, ...)
        self:Delay(0.2, function()
            Core.DamageInRadius(obj.Location, 2.0, "Enemy", 2, obj)
            self:End()                         -- 반드시 End/Cancel로 끝낸다
        end)
    end,
    OnTick = function(self, dt) end,           -- 매 프레임 (self.elapsed 사용 가능)
    OnEnd = function(self, cancelled) end,     -- 취소됐을 때 처리 (예: Core.Recover)
})
asc:GiveAbility(Spin)
asc:TryActivate("Ability.Attack.Spin")        -- 성공하면 인스턴스, 실패하면 nil
```
- 이번 발동에만 쓰는 값은 `self.data`에 둔다 (모듈 지역 변수 X).
- 어빌리티가 끝날 때 같이 떨어질 이펙트는 `self:ApplyEffectToSelf(def, { removeOnEnd = true })`.
- 플레이어 어빌리티는 `PlayerMeleeBridge.lua`처럼 별도 스크립트에서 `AbilitySystem.Find(obj)`로 ASC를 찾아 준다.
- 적 두뇌는 `Core.IsBusy()`(죽음·경직·멈춤·어빌리티 실행 중)가 true면 이동·새 행동을 하지 않는 패턴을 따른다.
  - 설정 `animLock = true`(MeleeBrain·RangedBrain 기본값)이면 애님 블루프린트가 `Attack`·`Hit`·`GetHitF`·`Cast`·`Rage`·`Fire` 상태를 재생(블렌딩 포함)하는 동안도 바쁜 것으로 보고, `Core.Tick`이 남은 이동을 멈춘다 (`Core.IsAnimLocked()`). 클립이 어빌리티보다 길어도 동작 도중에 돌거나 미끄러지지 않는다. 보스(`BossRobot`)는 패턴 중 이동하므로 끈 채로 둔다.
  - 죽으면 기본은 래그돌(`obj:StartRagdoll()`)이다. 설정 `ragdollOnDeath = false`면 래그돌 없이 애님 블루프린트 `Death` 상태(`IsDead` 변수)의 클립으로 쓰러진다 (MeleeWarrior). 래그돌이 실패하거나 꺼져 있으면 `deathMontage`가 있을 때 그것도 재생한다.
  - 인지·이동 (`EnemyCore` "인지·이동" 절, MeleeBrain·RangedBrain이 쓴다):
    - `requireSight = true`면 `Core.UpdateTarget`이 벽 너머의 대상은 찾지 않는다 (`closeSenseRadius` 안이거나 맞으면 알아챈다). 놓치면 `memoryTime`초 동안 `Core.LastSeenLocation()`으로 간다. 시야는 `Core.CanSee(actor)` (Visibility 채널 레이, 0.2초 캐시).
    - `Core.ChaseTo(location, dt, direct)`: 내비메시가 있으면(`useNavigation`) `MoveToLocation` 경로 이동, 없으면 벽을 피해 조향하고 1초 넘게 끼이면 옆으로 비켜 간다. `separationRadius` 안의 다른 적과는 서로 밀어낸다. `Core.StrafeTo(direction, dt, scale)`는 바라보는 방향을 두고 벽을 피해 옆·뒤로 움직인다.
    - `Core.MoveToward`(직선 이동)는 그대로 있다 (보스용).
  - 오브젝트 풀링: `EnemySpawner`(C++)가 만든 적은 `"Pooled"` 태그가 붙는다. 죽어도 `deathLifeSpan`으로 지우지 않고, 스포너가 `CorpseTime` 뒤 숨겨 두었다가 다음 생성 때 같은 액터의 Lua 스크립트를 처음부터 다시 시작한다 (`BeginPlay` → `Core.Setup`이 ASC를 새로 만든다).
    - 그래서 적 스크립트는 **상태를 `Core.Setup`/`BeginPlay`에서 초기화**해야 한다. 스크립트 지역 변수는 재시작 때 새로 만들어지지만, 액터 쪽 상태(태그, MaxWalkSpeed, 붙인 컴포넌트 등)를 바꿨다면 `BeginPlay`에서 되돌린다.
    - 풀에서 쉬는 적은 `"Enemy"` 태그가 없고 스크립트가 멈춰 있어 `FindActorsInRadius(..., "Enemy")`·`AbilitySystem.Find`에 걸리지 않는다.
  - 거리 LOD: 스포너의 적이 플레이어에게서 `LODDistance`(기본 45m, 적의 `loseRadius`보다 멀다)보다 멀면 Lua `Tick`이 `LODScriptInterval`(0.25초)마다 모인 `dt`로 한 번 불리고 애니메이션도 드물게 갱신된다. 그러니 `Tick(dt)`은 큰 `dt`에서도 맞게 동작해야 한다 (타이머는 `dt`로 빼고, 프레임 수를 세지 않는다).

### 7-3. 새 이펙트(버프·디버프·도트) 추가
```lua
local Effect = require("GAS/Effect")
local Slow = Effect.Duration({
    name = "GE_Slow", duration = { setByCaller = "Duration", default = 2 },
    grantedTags = { "State.Slowed" },
    modifiers = { { attribute = "MoveSpeed", op = "Multiply", magnitude = 0.5 } },
    stackLimit = 1,
})
local Poison = Effect.Duration({
    name = "GE_Poison", duration = 3, period = 1, executeOnApply = false,
    modifiers = { { attribute = "Damage", op = "Add", magnitude = 1 } },   -- 주기마다 실행
})
sourceAsc:ApplyEffectToTarget(targetActor, Slow, { setByCaller = { Duration = 1.5 } })
```
- Instant의 모디파이어는 Base를 바꾸고, Duration/Infinite의 모디파이어는 Current만 바꾼다(끝나면 원상복구).
- `period`가 있으면 모디파이어를 주기마다 Base에 실행한다 (도트).
- 크기(magnitude): 숫자 / `function(spec)` / `{ setByCaller = "Key" }` / `{ attribute = "AttackPower", from = "source", coefficient = 2 }`.
- meta 어트리뷰트(`Damage`, `Healing`)는 Instant나 period 이펙트로만 쓴다.

### 7-4. 이벤트·연출 붙이기
```lua
asc:On("Damaged", function(amount, spec) end)
asc:On("Died", function(spec) end)
asc:On("AttributeChanged", function(name, new, old) end)
asc:On("TagAdded", function(tag) end)
asc:RegisterCue("Cue.Hit", function(spec, event) Core.Shake(0.1) end)  -- 피격 연출
asc:SendEvent("Event.Parry", payload)  -- triggerEvents = { "Event.Parry" } 인 어빌리티가 발동
```

### 7-5. 디버그
- `AbilitySystem.DEBUG = true` → 태그 증감, 이펙트 적용/해제, 어빌리티 발동/취소가 로그에 남는다.
- `print(asc:Describe())` → 어트리뷰트·태그·이펙트·실행 중 어빌리티 한 줄 요약.
- `Core.DEBUG`(기본 true) → 적 피해·사망 로그.

---

## 8. 지켜야 할 규칙

1. 체력·무적·경직·사망 상태를 **지역 변수로 따로 들고 있지 않는다.** ASC 어트리뷰트/태그만 진실이다.
2. 데미지는 **`Combat.ApplyDamage` / `Core.DamageInRadius`** 로 준다. `Health`를 직접 `SetBase`로 깎지 않는다 (무적·이벤트·큐가 빠진다).
3. 쿨다운·지속 상태는 타이머 변수 대신 **이펙트 + 태그**로 만든다.
4. 이펙트·어빌리티 `name`은 고유하게, 태그는 5장 목록에 맞춰 짓고 새 태그는 문서에 추가한다.
5. ASC를 만드는 스크립트는 액터당 하나. 그 스크립트가 `Combat.InstallMessages(getAsc)`(적은 `Core.InstallMessages()`)를 부르고 `Tick`에서 `asc:Tick(dt)`(적은 `Core.Tick(dt)`)를 부른다.
6. 어빌리티는 반드시 `self:End()` 또는 `self:Cancel()`로 끝난다. 안 끝나면 OwnedTag가 남아 그 액터가 계속 바쁜 상태가 된다.
7. C++ 캐릭터(SwordCharacter, Zombie 등)는 GAS 밖이다. 이들과는 `OnDamage` 메시지 호환으로만 연결된다.

---

## 9. 알려진 차이·주의

- 적이 공격 *마무리 동작(recover)* 중에 경직되면 남은 마무리 시간 없이 경직이 풀리는 대로 다시 움직인다 (이전엔 마무리 시간을 다 채웠다). 예고(windup) 중 경직은 이전처럼 `recover`초 동안 멈춘다.
- `RangedToiletMech`는 좌우 총구 줄이 몸 중심에서 ±0.8m, 탄 판정 반경이 0.6m라 가만히 선 대상은 맞지 않는다 (전환 전부터 있던 동작).
