# Lua GAS (Gameplay Ability System) 가이드

> **AI 에이전트·팀원 필독.** `DefaultProject/Content/Scripts`의 전투 로직(체력, 데미지, 경직, 공격, 스킬, 버프)은 전부 이 Lua GAS 위에서 돈다.
> 전투 관련 스크립트를 새로 만들거나 고치기 전에 이 문서를 끝까지 읽는다. 언리얼 GAS 구조를 Lua로 옮긴 것이다. C++ 캐릭터 중 메카(AMechaCharacter)만 `Mecha/MechaGAS.lua`로 GAS에 이어져 있다 (4-1).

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
Scripts/Enemy/BossGolem.lua   보스 골렘, 몽타주 패턴 (Ability.Boss.Intro/PhaseShift + Ability.Golem.*)
Scripts/Player/PlayerHealth.lua      플레이어 ASC 주인
Scripts/Player/PlayerMeleeBridge.lua 플레이어 근접 공격 어빌리티
Scripts/Player/FPSCharacter.lua      FPS 사격. WeaponTrace로 맞은 "Enemy"에 Combat.ApplyDamage
Scripts/Player/PlayerHUD.lua         체력·탄약 HUD (게임 값만 읽는다). 메카에 붙으면 점령·보스·포털만 보인다
Scripts/Mecha/MechaGAS.lua          메카 ASC 주인 (C++ 메카 ↔ GAS 다리, Ability.Mecha.*). C++ 생성자가 붙인다
Scripts/Mecha/MechaDrop.lua         점령 완료 → 임시 컷씬(UI/MechaDropCutscene.widget) → 하늘에서 사선 강하 → E로 탑승 (DropZoneMain 점령 지점에 붙어 있다)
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
Core.StunMecha(actor, seconds)  -- 보스 강공격: 맞은 대상이 메카면 seconds초 기절 (4-1). 피해가 들어간 대상에만 부른다
```

- 대상에 ASC가 있으면 `GE_Damage`를 적용하고, 없으면 예전 `OnDamage` 메시지로 대신 보낸다.
- 데미지 크기 = `amount` × 시전자의 `AttackPower` (시전자 ASC가 없으면 ×1).
  시전자가 메카(ASC `isMecha = true`, MechaGAS가 단다)면 받는 쪽 ASC의 `mechaDamageTaken`(없으면 1)을 더 곱한다.
- 대상이 `State.Dead` 또는 `State.Invulnerable`이면 막힌다(false).
- 들어가면 대상 ASC에서 `Damaged(amount, spec)` 이벤트가 나가고, 체력이 0이 되면 `State.Dead` 태그가 붙으며 `Died(spec)` 이벤트가 나간다.
  - `spec.instigator`: 때린 액터, `spec.context.direction`: 밀 방향, `spec.context.hitPoint`: 맞은 위치(없을 수 있음), `spec.source`: 시전자 ASC(없을 수 있음)
- 적 설정 `hitParticle`이 있으면 피해를 받을 때마다 `hitPoint`(없으면 몸 가운데)에 그 파티클을 띄운다 (EnemyCore). 적마다 `Particles/BulletHit*.particle`을 쓴다. 맞은 자리는 몸 속 뼈 바디라서, 때린 쪽으로 `hitParticleOffset`(0.4m)만큼, 그리고 최소한 캡슐 바깥까지 꺼내서 띄운다 (메시에 가려지지 않게).
- 타격감 옵션 (EnemyCore): `hitParticleExtra`(같은 자리에 같이 띄울 파티클 목록), `hitHitStop`(맞을 때 히트스톱 초, `hitHitStopCooldown`마다 한 번만, `hitHitStopBigDamage` 이상이면 두 배). 보스(골렘·로봇)가 쓴다.
- 원거리 조준 (RangedBrain): `leadTarget`(0~1, 기본 0)만큼 대상이 움직이는 쪽을 앞질러 겨눈다 (대상 속도는 위치 변화로 잰다). `trackDuringAttack = true`면 일제사격(volley)마다 다시 겨눈다. `minFireDistance`보다 가까우면 쏘지 않고 물러난다 (기본 `preferMin`의 절반). 빨간 샷건 메카(`RangedMech`)는 셋 다 써서 파고들며 쏜다 (0.85 / true / 0).
- 사운드 (EnemyCore·MeleeBrain·RangedBrain): `hitSound`·`deathSound`·`swingSound`·`windupSound`·`impactSound`는 경로 하나 또는 목록(무작위로 고름)이다. 피격음은 `hitSoundCooldown`(0.07초)보다 자주 안 나고 높이는 `hitSoundPitch` 범위(기본 0.9~1.12)에서 무작위다. 원거리 사격음 높이는 `firePitch`가 있으면 volley의 `pitch` 대신 쓴다. 휘두르는 바람 소리(`swingSound`)는 가장 큰 순간이 파일 중간에 있으므로 `swingSoundLead`초만큼 타격보다 먼저 튼다 (MeleeBrain, 골렘). 적 전용 효과음은 `Content/Sounds/Enemy/`에 있고 `Tools/EnemyTest/make_enemy_sounds.py`로 다시 만든다. 재질별로 고른다: 로봇 장갑 `HitArmor1~3`, 거대 기계(황소·토일렛메카) `HitArmorHeavy1~2`, 골렘(돌+녹슨 철) `HitStone1~2`·`HitStoneArmor`. 거미도 로봇이라 `HitArmor1~3`(높이 1.02~1.18)·`DeathRobot`·`SwingServo`·`BladeImpact`를 쓴다 (`HitCreature1~2`·`DeathCreature`·`SpiderScreech`·`SpiderSlam`은 지금 쓰는 곳이 없다). 충돌·폭발음은 Kenney "Impact Sounds"·"Sci-fi Sounds"(CC0) 실제 녹음을 겹쳐 가공했고, 총성(`ShotgunBlast`·`RapidShot`)은 실제 소총 녹음을 가공한 것이다. 다시 만들려면 두 팩을 받아 `--kenney=<폴더>`로 준다 (원본은 저장소에 없다, `Sounds/Enemy/CREDITS.txt`).
- `Core.FireGroundProjectile`에 `decal = false`를 주면 바닥 데칼 없이 `burst` 파티클을 `burstInterval`마다 지나간 자리에 남긴다. 보스의 충격파가 이렇게 쓴다 (보스 공격 자리에는 데칼을 안 남긴다).
- 예전 메시지 호환 (`Combat.InstallMessages`가 등록):
  - `OnDamage(amount, instigator, direction)` → GE_Damage, `IsDead()` → State.Dead, `Heal(amount)` → GE_Heal, `GetAbilitySystem()` → ASC
  - 적은 `Core.InstallMessages()`가 위 4개 + `OnHit(other)`(기존 C++ 총알 → 피해)를 등록한다.
- 게임 값 신호는 이전과 같다: `PlayerHealth/PlayerMaxHealth/PlayerDead`, `EnemyKilled`, `BossActive/BossHealth/BossPhase/BossDead`, GameFlow 태그 액터에 `OnPlayerDead`/`OnBossDead`.

### 4-1. 메카 (C++ AMechaCharacter) 다리

메카의 공격·체력은 C++가 돌리고, `Mecha/MechaGAS.lua`(C++ 생성자가 모든 메카에 붙인다)가 그것을 ASC로 잇는다.

- **메카가 맞을 때**: 적은 평소처럼 `Combat.ApplyDamage(적, 메카, amount)`. 메카 ASC의 어트리뷰트 셋(`Combat.Set`을 Extend)이 `Damage`를 C++ `ApplyMechaPointDamage`로 넘긴다 → 배리어가 먼저 받고, 진짜 체력은 C++ `MechaHealthComponent`에서 깎인다.
  ASC `Health/MaxHealth`는 C++ 체력을 줄인 거울이다 (`CONFIG.maxHealth` 40 = C++ 1000, GAS 1 = C++ 25). 매 Tick C++ 값으로 다시 맞추고, C++ 체력이 0이면 `State.Dead` + `Died`.
- **메카가 때릴 때**: C++ 검·검기는 `UMechaDamageReceiverComponent`만 친다. 적은 `Core.Setup`에서 `obj:AddMechaHitReceiver()`로 받개를 달고(캡슐 크기), 맞으면 그 액터 스크립트의 `OnMechaHit(damage, attacker, direction, position, ranged, attackId)`가 불린다 (`Core.InstallMessages`가 등록 → `Combat.ApplyDamage`). 죽으면 `SetMechaHitReceiverEnabled(false)`.
  피해 = C++ raw 피해(검 25, 3타 ×1.5, 차지 ×1/1.8/3) × 메카 `AttackPower`(기본 0.1). 메카 ASC에 AttackPower 버프를 걸면 모든 메카 공격이 세진다. 여기에 맞는 적의 `mechaDamageTaken`(EnemyCore 설정, 잡몹 기본 4 / 골렘·로봇 보스 1)을 곱한다: 검 한 번이 잡몹에겐 10이라 한 방에 쓸리고, 보스전 밸런스는 그대로다. 골렘 배리어 돔(BossShield)은 자기 ASC라 1이다.
- **어빌리티**: C++ 입력이 공격을 돌리고, MechaGAS가 `GetMechaGASState()`/`GetMechaChargeState()`를 매 Tick 읽어 `Ability.Mecha.*`를 켜고 끈다 (5장 표). 배리어 키는 `MechaController.lua` → `SendMessage("ActivateMechaBarrier")` → `MechaBarrier` 어빌리티 → `TryDeployMechaBarrier`.
- **플레이어 여부**: 조종 중인 폰일 때만 `"Player"` 태그와 `PlayerHealth/PlayerMaxHealth/PlayerDead`를 쓴다. 메카 탑승은 `PossessPawn(mecha)` (Lua 전역).
- **스킬 1·2·3** (`CONFIG.skills`): `MechaController.lua`가 1·2·3번 키(Shift 없이)를 받으면 `SendMessage("ActivateMechaSkill", 번호, 카메라 yaw)` → `Ability.Mecha.Skill1~3`.
  땅에 서 있고 근접·차지·돌진·퀵 부스트 중이 아닐 때만 발동한다. 카메라 쪽으로 돌아선 뒤 C++ 절차적 동작 `obj:PlayMechaSkillPose(번호, 길이)`(UMechaAnimInstance::ApplySkillPose)을 틀고,
  그 동작의 시각(`hits`·`at`)에 맞춰 범위 피해·경직·날려 보내기(보스 제외)를 준다. 동작 중(`IsMechaSkillPosing`)에는 이동·점프·돌진·퀵 부스트(Lua)와 근접·차지·돌진 베기(C++)가 막힌다. 쿨다운 5 / 9 / 7초.
  이펙트는 `SpawnParticle(..., { scale = n })`로 키워 띄운다.
  스킬 동작은 C++ `UMechaAnimInstance::ApplySkillPose`(3번은 `Skill3Keys` 키프레임)가 만들고, 베는 구간(`Skill1/2/3Slashes`)에는 `UMechaCombatComponent`가 칼을 따라 검 궤적을 그린다. 키프레임·베기 구간 시각을 바꾸면 `CONFIG.skills`의 `duration`·`hits` 시각도 같이 맞춘다.
  HUD: `MechaGAS.lua`의 `UpdateSkillHUD`가 매 Tick `obj:SetMechaSkillHUD(번호, 남은 쿨다운, 쿨다운, 사용 가능)`으로 넘기고, `UMechaHUDWidget`이 Q/E/RMB 카드 위 줄에 1·2·3번 카드를 그린다.
- 착지 충격파 같은 일회성 스킬은 이벤트로 발동: `mecha:SendMessage("MechaLanded", radius, damage)` → `Event.Mecha.Landed` → `MechaLanding`.
  `MechaLanding`은 반경 안 살아 있는 적을 전부 경직(`landingStun`)시키고 바깥(바로 밑이면 아무 쪽)으로 `actor:Launch`로 날려 보낸 뒤,
  `landingDamageDelay`초 뒤(공중에서) 거리 감쇠 피해를 준다 (죽으면 공중에서 래그돌). 그때 죽인 수를 게임 값 `MechaLandingKills`에 더하고 `MechaLandingCount`를 1 올린다
  (DropZoneWaveGates: `refillAfterMechaLanding` 웨이브는 강하로 죽은 적을 처치 수에서 빼고 남은 적을 C++ `spawner:SpawnRemainingNow(n)`으로 한 번에 내보낸다). 연출(컷씬·낙하 자세 `SetMechaDropPose(fall, hero)`·
  충격파 파티클 `MechaDropShockwave`·먼지 고리)은 MechaDrop.lua가 맡는다. 낙하·착지 자세는 C++ `UMechaAnimInstance::ApplyDropPose`가
  마디 방향을 컴포넌트 공간에서 직접 잡는다 (낙하: 두 팔 V자·한 무릎 들기 / 착지: 골반을 내리고 오른발은 IK로 넓게 딛고 왼무릎을 꿇고
  왼주먹으로 땅을 짚는다, 2.5초 버틴 뒤 일어선다). 컷씬 뒤엔 시네마틱 카메라가 강하·착지·적이 날아가는 장면을 보여 주고 플레이어 시점으로 돌아온다 (그동안 게임 값
  `CinematicActive` = 1 → PlayerHUD가 HUD를 내린다). 컷씬부터 시네마틱이 끝나고 `invulnerableGrace`초까지 보병 플레이어는
  `GE_MechaDropCutsceneInvulnerable`(State.Invulnerable)로 무적. 충격파·추진기 파티클이 쓰는 건담 머티리얼은
  `AMechaCharacter::BeginPlay`가 `AGundamCharacter::EnsureParticleMaterials()`로 등록한다 (건담이 없는 씬에서 파티클이 깨지지 않게).
- 피격 애니메이션은 C++ `UMechaAnimInstance`가 맡는다: 체력 컴포넌트의 `HitCount/LastDamage/LastDirection`을 보고 맞을 때마다 변형 하나를 고른다 — 뒤로 젖힘 / 몸통 비틀림(맞은 어깨가 밀리고 머리가 반대로) / 무릎 꺾임(앞으로 접힘) / 크게 휘청(강타 전용, 머리가 늦게 꺾이고 팔을 허우적댐). 같은 변형은 연달아 나오지 않고 세기는 피격마다 0.85~1.15배로 흔들린다 (C++ 피해 90 이상이 최대). 파괴되면 주저앉는다. Lua 쪽은 할 일이 없다 (`ApplyMechaPointDamage`를 거치면 저절로 나온다).
- 강공격(한 번에 GAS 체력 `knockbackFrom` 이상)에 맞으면 `MechaGAS.lua`가 때린 쪽 반대로 `obj:Launch` 해서 밀려난다. 벽을 등지고 밀려 카메라가 몸 안까지 당겨지면 C++ `UMechaSpringArmComponent`가 그동안 메카 메시(무기 포함)를 숨긴다 (파괴된 뒤에는 숨기지 않는다).
- 파괴되면(`Died`) `MechaGAS.lua`가 파괴 연출을 돌린다: 관절(`CONFIG.deathPops`)에서 작은 폭발이 이어지고 `deathBlastAt`초에 큰 폭발·충격파·그을음 자국·화면 흔들림·히트스톱, 그 뒤 잔해에서 불꽃이 잠시 튄다. 몸은 C++ 파괴 자세(주저앉음)로 남는다. 조종 중이던 메카면 잔해 둘레 8방향을 `Raycast`로 재서 가장 트인 쪽에 카메라(`ACameraActor`)를 띄워 `SetViewTargetWithBlend`로 넘긴다 (이 엔진의 `FRotator` 피치는 +가 아래).
- **보스 강공격 기절**: 보스가 강공격으로 메카를 맞히면 `Core.StunMecha(actor, seconds)`가 `GE_Stun`(State.Stunned)을 건다. 메카 ASC에만 `mechaStaggerable = true`가 있어서 맨몸 플레이어·적에게는 안 걸린다. 길이는 보스 설정에 있다: 골렘 `cfg.mechaStun`(발 구르기 0.8 / 내려찍기 1.4 / 도약 1.8 / 돌진 끝 휘두르기 1.2 / 회전 0.9 / 파운드 1.2 / 2연속 2타 1.5), 로봇 보스 `slamMechaStun` 1.3 / `chargeMechaStun` 1.1. 잔타(콤보·잽·쓸기·충격파·포격)는 기절시키지 않는다.
  `MechaGAS.lua`는 State.Stunned가 붙으면 C++ `obj:SetMechaStunned(남은 시간)`을 부른다. C++가 그동안 이동·공격·충전·부스트·배리어 입력을 막고, 하던 공격·돌진·상승을 끊고, `UMechaAnimInstance` 기절 애니메이션을 튼다: 맞는 순간 뒤로 젖혀짐 → 무릎이 꺾여 앞으로 숙임 → 골반이 좌우로 쏠리며 고개가 돌고 팔과 칼이 늘어짐(칼끝이 바닥에 끌림, 발은 IK로 고정) → 고개를 털며 일어남. 기절하는 동안 몸 곳곳에서 불꽃이 튄다. 기절 중 또 맞아 길어지면 늘린 시간을 다시 보낸다. 풀리면 `CONFIG.stunGuard`(1.5초) 동안 `GE_MechaStunGuard`(State.SuperArmor)가 걸려 연달아 기절하지 않는다. 남은 기절 시간은 `obj:GetMechaStunRemaining()`.
- **피격 판정은 몸 크기를 본다**: `Core.FindInCylinder`(→ `Core.DamageInRadius`, 지면 발사체, 보스 부채꼴·회전)는 대상 캡슐이 기준 몸(반지름 0.5, 절반 높이 1.0)보다 큰 만큼 판정을 넓힌다 (`Core.BodyExtra(actor)`). 플레이어 판정은 그대로이고 메카(0.85 / 2.0)는 몸 가장자리·다리에 닿아도 맞는다. 적 공격 판정을 새로 짤 때도 `Core.FindInCylinder`나 `Core.BodyExtra`를 쓴다.

---

## 5. 태그 목록

새 태그를 만들면 `GAS/Tags.lua` 맨 위 목록과 이 표에 추가한다. 부모로 물으면 자식도 걸린다 (`HasTag("State")`).

| 태그 | 의미 |
|---|---|
| `State.Dead` | 죽음. 피해·회복·대부분의 어빌리티를 막음 |
| `State.Invulnerable` | 무적. 피해를 막음 (플레이어 피격 직후, 보스 등장·전환 연출) |
| `State.Stunned` | 경직 (`GE_Stun`). 이동·발동을 막고 `cancelOnTags`로 공격을 끊음 |
| `State.SuperArmor` | 경직 면역 (`GE_Stun`이 안 걸림). 보스 돌진 중, 골렘 망치 내리치는 순간·도약 강타·회전 중·발 구르기 직전, 메카 기절이 풀린 직후(`GE_MechaStunGuard`) |
| `State.Recovering` | 공격이 끊긴 뒤/패턴 뒤 잠시 멈춤 (`GE_Recover`) |
| `State.Attacking` | 공격 어빌리티가 도는 동안 (activationOwnedTags) |
| `State.Groggy` | 보스 기절(그로기) 중 (`GolemGroggy`). 다른 패턴·페이즈 전환을 막음. 함께 `State.SuperArmor`가 붙어 경직이 기절 몽타주를 끊지 않음 |
| `Ability.Attack.Melee` / `Ability.Attack.Ranged` | 근접/원거리 공격 어빌리티 (플레이어·적 공용 이름) |
| `Ability.Boss.Intro` / `Ability.Boss.PhaseShift` | 보스 등장 / 2페이즈 전환 |
| `Ability.Boss.Pattern.Slam` / `.Charge` / `.Barrage` | 보스 패턴 (전환 때 `Ability.Boss.Pattern`으로 한 번에 취소) |
| `Ability.Boss.Groggy` | 보스 기절 (BossGolem `GolemGroggy`). `Ability.Golem`이 아니라서 패턴 취소에 같이 끊기지 않음 |
| `Ability.Golem.Light.Combo` / `.Jab` / `.Sweep` / `.Stomp` | 골렘 약공격 (3타 콤보 / 빠른 2연타 / 돌아서며 가로 휘두르기 / 발 구르기). 전환 때 `Ability.Golem`으로 한 번에 취소 |
| `Ability.Golem.Heavy.Slam` / `.Leap` / `.Spin` / `.Pound` / `.DoublePound` / `.Dash` | 골렘 강공격 (점프 내려찍기 / 도약 강타 / 회전 후려치기 / 지면 충격파 / 2연속 내려찍기 / 돌진 강타). 기절 게이지 2배는 `Ability.Golem.Heavy`로 판단 |
| `Cooldown.<어빌리티 name>` | 어빌리티 쿨다운 (자동 생성. 예: `Cooldown.PlayerMelee`, `Cooldown.EnemyMelee`) |
| `Cooldown.Boss.Pattern` | 보스 패턴 사이 간격 (BossRobot `GE_BossPatternCooldown`, BossGolem `GE_GolemPatternCooldown`) |
| `Boss.Phase2` | 보스 2페이즈 (BossRobot `GE_BossPhase2`, BossGolem `GE_GolemPhase2`) |
| `Boss.Charging` | 골렘이 멀리 있는 대상에게 뛰어가는 중 (`GE_GolemCharge`, MoveSpeed 배율). 패턴을 시작하면 뗀다 |
| `Ability.Golem.Heavy.AirGrab` / `.EmpRoar` | 전용 AirGrab / EmpRoar 몽타주 대공 잡기·EMP 포효 |
| `Ability.Golem.ShieldChannel` | 전용 ShieldChannel / ShieldBreak 몽타주 배리어 패턴 |
| `Cooldown.GolemAirGrab` / `Cooldown.GolemEmpRoar` / `Cooldown.GolemShieldChannel` | 대공 잡기 / EMP / 배리어 개별 쿨다운 |
| `Boss.ShieldChannel` | 배리어 패턴 중. 몸은 `State.Invulnerable`, 돔 ASC에만 검기 피해를 적용 |
| `State.MechaEmpDisabled` | `GE_GolemEmpDisruption` 동안 EN 소진·회복/부스트 봉쇄. MechaGAS 태그 추가/제거가 C++ 동기화 |
| `Ability.Mecha.Melee` / `.ChargeSlash` | 메카 근접 콤보 / 우클릭 차지 베기 (C++ 상태를 따라 켜지고, 도는 동안 `State.Attacking`) |
| `Ability.Mecha.QuickBoost` / `.Assault` | 메카 퀵 부스트(시작 0.3초 `State.Invulnerable` 회피) / 돌진 (부딪힌 적에게 들이받기 피해·경직) |
| `Ability.Mecha.Barrier` / `.Landing` | 메카 배리어 전개 / 낙하 착지 충격파 (`Event.Mecha.Landed`로 발동) |
| `Ability.Mecha.Skill1` / `.Skill2` / `.Skill3` | 메카 스킬 1·2·3번 키: 회전 베기(주변 8.5m 두 번) / 대지 강타(12m 충격파·날려 보냄) / 검풍 난무(사선 내려베기·올려베기 130° 13m → 두 손 내려찍기 70° 16m → 휘감기 220° 16m). 도는 동안 `State.Attacking`+`State.SuperArmor` |
| `State.Barrier` | 메카 배리어가 펼쳐져 있는 동안 (`MechaBarrier`) |
| `Event.Mecha.Landed` | 메카 착지 게임플레이 이벤트 (`asc:SendEvent`, payload `{ radius, damage }`) |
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
  - **몽타주 패턴 (BossGolem)**: 공격은 애님 블루프린트 상태가 아니라 몽타주로 돈다 (`obj:GetAnimGraph():PlayMontage`). 블루프린트에 `FullBody` 슬롯 노드가 있어야 재생된다 (`BossGolem.animblueprint`: 상태 머신 → FullBody Slot → Output Pose).
    - 판정 시간은 몽타주 기준 초를 `AnimRate` 어트리뷰트로 나눠 `self:Delay`로 건다. 2페이즈 이펙트가 `AnimRate`를 올리면 몽타주와 판정이 같이 빨라진다.
    - 어빌리티가 취소되면(경직·전환·사망) `OnEnd`에서 `graph:StopMontage("FullBody", blend)`로 몽타주를 멈춘다. 안 멈추면 경직 애니메이션 위에 공격 몽타주가 계속 덮인다.
    - 점프 내려찍기는 반대로 클립에 높이만 있고(루트 모션 없음), 시작할 때 대상까지 거리로 점프 거리를 정해 이륙~착지 동안 `obj:OverrideGroundVelocity`로 캡슐을 옮긴다. 거리가 매번 달라야 해서 고정 거리인 루트 모션 대신 이렇게 한다.
    - 도약 강타의 클립(Attack4)은 한 걸음 뛰어드는 정도라, 공중 구간에는 `graph:SetMontagePlayRate`로 몽타주를 `leapHang`배로 느리게 돌리고 메시 컴포넌트의 상대 위치를 올려(`SetLift`) 높이 뛴 것처럼 보이게 한다. 캡슐은 바닥에 둔 채 `OverrideGroundVelocity`로 대상이 갈 곳까지 옮긴다 (속도를 덮어쓰면 루트 모션은 버려진다). 판정 시각은 느려진 만큼 늘려 잡는다(`LeapAt`). 착지 판정은 시작할 때 예측한 바닥 원 그대로 쓴다 (예고와 판정이 일치).
    - 돌진 강타(`GolemDashStrike`)는 휘두르기 클립(Attack1)이 망치를 감는 동안 sin 모양 속도로 돌진하고(조금씩 대상 쪽으로 꺾는다) 그대로 넓게 휘두른다. 돌진 중 몸에 닿으면 박치기 피해. 멀리 있거나 뛰어서 쫓아가던 중(`Boss.Charging`)이면 가중치가 크게 오른다.
    - 약공격 판정마다 직전에 짧게 내딛고(`lunge`), 망치가 지나간 호를 따라 바닥 자국·파티클을 남긴다(`SwingTrail`).
    - 거리 값은 메시 배율 0.021 기준이다. 씬 메시가 크면(보스방 0.05) `Reset`이 `SCALED_KEYS`·`SCALED_HITS`를 그 비율로 늘린다 (`cfg.bodyScale`). 새 거리 설정을 만들면 목록에 넣는다. 캡슐(충돌·메카 피격 받개)도 `capsuleScaleMax`배까지 같이 키우고(`TrySetCapsuleHalfHeight` + `SetCapsuleRadius`), 발이 그대로 있게 메시를 내린다.
    - 회전 후려치기는 액터를 돌리지 않고 클립 안에서 골반을 한 바퀴 돌린다. 판정은 망치 각도(`spinHammerAngle` + 회전각, 클립의 `SPIN_*`와 같은 값)가 지나간 방향의 대상을 한 번씩 친다.
    - 지면 충격파는 겨누는 순간(`poundAimAt`) 방향을 정해 줄 예고를 띄우고, 찍을 때 `Core.FireGroundProjectile`로 바닥을 타고 가는 충격파를 보낸다.
    - **두뇌**: 매 프레임 대상을 읽는다(`brain.read`: 속도·평균 거리·각도·뒤/붙은 시간·다가오는 속도·강공격 회피율·최근 받은 피해·못 맞힌 시간·대상 체력).
      - 패턴 고르기: 거리·각도(`front` 패턴은 앞쪽 `frontAngle` 안)·쿨다운으로 후보를 거른 뒤 상황 배율을 곱해 랜덤 (`Weights`). 약공격 3연속 뒤 강공격 강제 / 강공격 2연속 뒤 약공격 우선, 같은 패턴·ABAB 반복 감소.
      - 이어 치기: 패턴마다 `ChainAt`으로 끝 무렵 `PickFollowUp`을 불러 상황에 맞는 다음 패턴으로 바로 잇는다 (`FOLLOW_UPS` 표, 1페이즈 1번 / 2페이즈 2번까지).
      - 내다보기: 점프·도약·충격파는 `Predict`로 대상이 갈 곳을 겨눈다. 회피율이 높을수록 정확해진다. 공격성(`Aggression`)이 패턴 간격·간보기·이어 치기·강공격 비중을 바꾼다.
      - 간보기는 대상이 옆으로 가는 쪽으로 따라 돌고, 멀면 뛰어서 다가간다(`GE_GolemCharge`).
    - **기절(그로기)**: `onDamaged`에서 받은 피해를 기절 게이지에 쌓고(강공격 중에 맞으면 2배), 가득 차면 `GolemGroggy`(6초 몽타주, 4.6초 무방비)를 건다. 슈퍼아머 중(공중)에 차면 `Tick`이 슈퍼아머가 풀리는 프레임까지 미룬다. 기절 중 체력이 50% 아래로 내려가면 페이즈 전환은 일어난 뒤에 한다. HUD 신호: `BossGroggy`(게이지 0~1), `BossStunned`(기절 중 1). 골렘은 죽을 때 래그돌 없이(`ragdollOnDeath = false`) 블루프린트 Death 상태(Death1)로 쓰러진다.
    - 골렘 클립은 `Tools/EnemyTest/anim_retarget/make_golem_attacks.py`로 굽는다 (ComboLight = Attack3→Attack2, HammerSlam = 새로 만든 점프 내려찍기, HammerPound = 같은 동작 제자리, DoublePound / Stomp / Spin = 새로 만든 2연속 내려찍기·발 구르기·회전 후려치기, Groggy = 새로 만든 기절(한쪽 무릎 꿇기), Attack4 루트 모션 켬). Sweep·QuickJab 몽타주는 원본 Attack1·Attack3를 그대로 쓴다.
  - 죽으면 기본은 래그돌(`obj:StartRagdoll()`)이다. 설정 `ragdollOnDeath = false`면 래그돌 없이 애님 블루프린트 `Death` 상태(`IsDead` 변수)의 클립으로 쓰러진다 (MeleeWarrior). 래그돌이 실패하거나 꺼져 있으면 `deathMontage`가 있을 때 그것도 재생한다. 죽는 순간 `obj:SetBlocksPawns(false)`로 캡슐이 다른 캐릭터(Pawn·스포너 적)를 막지 않게 해서, 쓰러지는 몸이 길을 막지 않는다 (바닥·총알 충돌은 그대로). 래그돌 profile도 캐릭터를 무시한다. 스포너가 풀에서 다시 꺼낼 때 되돌린다.
  - 인지·이동 (`EnemyCore` "인지·이동" 절, MeleeBrain·RangedBrain이 쓴다):
    - `requireSight = true`면 `Core.UpdateTarget`이 벽 너머의 대상은 찾지 않는다 (`closeSenseRadius` 안이거나 맞으면 알아챈다). 놓치면 `memoryTime`초 동안 `Core.LastSeenLocation()`으로 간다. 시야는 `Core.CanSee(actor)` (Visibility 채널 레이, 0.2초 캐시).
    - `Core.ChaseTo(location, dt, direct)`: 내비메시가 있으면(`useNavigation`) `MoveToLocation` 경로 이동, 없으면 벽을 피해 조향하고 1초 넘게 끼이면 옆으로 비켜 간다. `separationRadius` 안의 다른 적과는 서로 밀어낸다. `Core.StrafeTo(direction, dt, scale)`는 바라보는 방향을 두고 벽을 피해 옆·뒤로 움직인다.
    - 내비 목표는 `RaycastGround`로 바닥에 내려서 넘긴다 (내비메시는 목표점을 위아래로 MaxStepHeight + 2셀까지만 찾으므로, 캡슐 중심을 그대로 넘기면 `GoalProjectionFailed`). 경로 요청이 실패하면 이유가 바뀔 때마다 `[Enemy] ... navigation failed: <상태>`를 로그에 남기고 조향으로 간다.
    - 스포너가 만든 적은 `bUsePhysXGroundMovement = true`이고 `UPathFollowingComponent`가 붙는다 (EnemyArena와 같음). 경로 이동 컴포넌트가 없으면 `MoveToLocation`이 바로 `QueryFailed`(5)를 돌려주고, 지면 이동이 꺼져 있으면 내비 에이전트가 계단 높이 0으로 잡혀 Zombie 프리셋에 맞지 않는다. 씬에 직접 놓는 Lua 적도 이 둘이 있어야 경로를 따라간다.
    - **근접 포위 (MeleeBrain)**: 대상이 `surroundRadius`(10m) 안이면 대상 주변 공격 거리 고리에서 자기 자리(방향)를 하나 맡아 그쪽으로 돌아 들어가 때린다. 자리는 맡을 때의 순번(대상에게 나보다 가까운 아군 수)으로 정한다: 정면, 양옆 60도, 120도, 뒤 순. 대상에서 벽에 막힌 방향은 건너뛰고, 자리가 대상 너머면 옆으로 크게 돌아서 간다. 2초 넘게 자리에 못 다가가면 다음 자리로 바꾼다. 이미 아군이 서 있는 자리는 건너뛴다.
      - 자리 고리 반지름은 `attackRange × 0.92`, 자리 간격은 이웃 캡슐이 겹치지 않게 캡슐 반지름으로 정한다 (스파이더 0.85m면 정면·양옆 90도·뒤 4자리).
      - 비켜 주기: 공격 거리 안에서 쿨다운을 기다리는 동안 바로 뒤(같은 방향, 더 먼 쪽)에 못 들어온 아군이 있으면 자리를 내준다. 이웃 자리가 비었으면 대상을 바라본 채 옆걸음으로 옮기고("ring"), 다 찼으면 바깥 옆으로 0.9초 물러났다가 새 자리를 맡아 다시 들어온다("backoff"). 좁은 통로처럼 비킬 데가 없으면 그대로 있는다.
    - 경로 이동 중에도 아군 분리 힘(`separationRadius` 2.4m, `separationWeight` 0.7)을 경로 방향에 얹는다. 같은 길로 오는 적끼리 겹쳐 버벅이지 않고 옆으로 벌어진다.
      - `Core.ChaseTo`는 내비 경로를 따라가면 true를 돌려준다.
    - 다른 적에게 둘러싸여 못 움직일 때(분리 힘이 클 때)는 무작위 옆걸음(끼임 탈출)을 하지 않는다.
    - `Core.FaceLocation/FaceDirection(target, instant)`는 몸을 한 번에 꺾지 않고 `turnRate`(기본 720도/초)로 돌린다. 매 프레임 부르는 곳(조향·옆걸음·대기)은 그대로 두고, 공격·스킬 시작처럼 한 번만 부르는 곳은 `instant = true`를 넘긴다. 분리 힘도 0.15초마다 목표만 다시 구하고 실제 값은 매 프레임 부드럽게 따라가서, 이동 방향과 몸이 툭툭 꺾이지 않는다.
    - `EnemySpawner`가 만든 적은 캡슐 object type이 `Destructible`(스포너 적 전용으로 씀)이고 서로 `Ignore`라 몸으로 막지 않는다 (C++ 캐릭터 이동 스윕이 양쪽 response를 본다). 좁은 통로에서 서로 끼지 않고, 간격은 위의 분리 힘과 포위 슬롯이 맡는다. 플레이어·벽·총알에는 그대로 막힌다.
    - 경로 이동 중 1.5초 넘게 거의 못 움직이면(다른 적·소품에 막힘) 1초 동안 조향으로 빠져나왔다가 다시 경로를 찾는다.
    - **점령·몰려오는 적**: `DropZoneCapturePoint.lua`(점령 지점)가 다 차면 `SetGameValue("DropZoneCaptured", 1)`을 켠다. `EnemySpawner`의 `ActivationGameValue`가 이 이름이면 그때 깨어나고, `ActivationBurstCount`만큼 한꺼번에 만든다. `bHuntPlayer`를 켠 스포너의 적은 액터 태그 `"Hunt"`가 붙어, `Core.UpdateTarget`이 감지 없이 바로 플레이어를 대상으로 삼는다 (GAS 태그가 아니라 액터 태그다). 테스트는 PIE 중 콘솔 `SetGameValue DropZoneCaptured 1`.
    - **플레이어가 발견하면 인지**: 설정 `noticeWhenSeen`(기본 true)이면 `Core.UpdateTarget`이 대상을 찾을 때(`retargetInterval`마다) `Core.SpottedByPlayer()`를 먼저 본다. 조종 중인 플레이어 폰의 카메라 화면 안에 적이 들어오고 벽에 가려지지 않았으면(`ProjectObjectiveToScreen`의 카메라 레이, 또는 그 레이가 손에 든 무기·다른 적에 막혔을 때는 화면 범위 안 + 플레이어가 이쪽(정면 ±60°)을 보는 중 + 적 쪽 `Core.CanSee`), `detectionRadius`·`requireSight`와 상관없이 그 플레이어를 대상으로 잡는다. `noticeWhenSeenRadius`(100m)보다 멀면 무시한다. 경보는 퍼뜨리지 않는다. 보스(골렘·로봇)는 등장 연출 때문에 `noticeWhenSeen = false`다.
    - **끝까지 추적**: 설정 `chaseForever`(기본 true)면 한 번 찾은 대상은 죽을 때까지 놓지 않는다. 멀어지거나(`loseRadius`) 시야에서 사라져도(`memoryTime`) 포기하지 않고, `Core.ChaseGoal`은 마지막으로 본 곳 대신 대상의 지금 위치를 준다. false면 아래 규칙대로 놓친다. DropZone 웨이브는 시작할 때(그 뒤 3초 동안) `DropZoneWaveGates`가 그 웨이브 스포너 25m 안의 적 전원에게 `OnAlert`로 플레이어를 알려서, 미리 서 있던 적도 대상을 잡고 죽을 때까지 쫓는다. 인식 거리 기본값: EnemyCore 40m, 근접 50m, 원거리 60m, `closeSenseRadius` 10m.
    - **어그로·경보**: 맞거나 경보를 받으면 `Core.Aggro`로 `aggroTime`(15초) 동안 대상의 지금 위치를 알고 쫓는다. 그동안은 시야·`memoryTime`을 무시하고 `loseRadius` 대신 `aggroLoseRadius`(80m)까지 쫓는다 (멀리서 쏴도 반응한다). 쫓을 곳은 `Core.ChaseGoal(actor)` (보이거나 어그로면 지금 위치, 아니면 마지막으로 본 곳).
      - 대상을 처음 찾거나 맞으면 `alertRadius`(15m) 안의 다른 적에게 `OnAlert(instigator, hops)` 메시지를 보낸다 (`Core.AlertNearby`, 2초에 한 번). 받은 적이 대상이 없었고 `hops`가 남았으면 한 번 더 퍼뜨린다.
      - 플레이어 사격(`Player/FPSCharacter.lua`)은 `Core.AlertInRadius`로 총구 주변 `shotNoiseRadius`(30m)와 탄착점 주변 `impactNoiseRadius`(8m)의 적에게 경보를 보낸다 (총소리).
      - 보스는 `ignoreAlerts = true`라 경보로 등장 연출이 먼저 시작되지 않는다.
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
-- 주의: Core.Shake는 보스 스크립트(Core.ALLOW_SHAKE = true)에서만 흔든다. 공격 예고 데칼(Core.ShowTelegraph/ShowLineTelegraph)은
-- Core.SHOW_ATTACK_TELEGRAPHS = false라 꺼져 있다 (공격이 아닌 표시는 마지막 인자 force = true)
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
7. C++ 캐릭터(SwordCharacter, Zombie 등)는 GAS 밖이다. 이들과는 `OnDamage` 메시지 호환으로만 연결된다. 예외는 메카(4-1): `MechaGAS.lua`가 C++ 체력·공격을 ASC에 잇는다.

---

## 9. 알려진 차이·주의

### 골렘 비행 대응·검기 배리어

- `BossGolem.lua` CONFIG: 체력 180, groggyMax 75. 비행 높이는 지형 레이(160m)와 메카 캡슐 바닥 기준, 공중 2초 또는 높이 7m부터 대공 잡기가 선택 최우선이다. 대공 쿨다운/거리 밖이면 EMP를 우선한다. EMP 뒤에는 대공/내려찍기/돌진으로 이어 친다.
- `GolemAirGrab`은 몽타주를 `airGrabSpeed`(1.6)배로 돌리고, 예고·도약 내내 대상의 3D 속도(어빌리티가 직접 잰다)로 잡는 순간 위치를 내다보며 따라간다(`airGrabLead`, 상한 `airGrabMaxLead`). 손 판정은 `airGrabCatch` 앞뒤 `airGrabCatchWindow` 동안 매 Tick 본다. 캡슐은 지상 이동, `SetLift`와 클립 root Z로 메시가 도약한다. 실제 `hand_l` 위치와 캡슐 크기로 잡기 판정 후 `Combat.ApplyDamage` → `Core.StunMecha`가 성공하면 강한 하강 `Launch`를 한다. `State.SuperArmor` 기절 면역과 퀵부스트 무적을 우회하지 않는다.
- `GolemEmpRoar`는 `IsRaging`을 사용하지 않는다. `GE_GolemEmpDisruption`이 `State.MechaEmpDisabled`를 2.5초 부여한다. 메카 ASC 주인(`MechaGAS.lua`)이 태그 추가/제거에서 `SetMechaEmpDisabled(bool)`로 C++를 동기화한다. `DrainMechaEnergy()`는 EN을 0으로 만들고 퀵/어설트/상승/공격 활공을 끊는다. C++에는 별도 봉쇄 타이머가 없다. 무한 EN 설정도 EMP 봉쇄 중에는 소모/부스트를 허용하지 않는다.
- 2페이즈부터 고정된 아레나 바닥 + `ceilingHeight`(기본 13m)에 전기장이 생긴다. 캡슐 윗부분이 닿으면 1초 간격으로 `Combat.ApplyDamage`와 `Core.StunMecha`. 근접 경고는 `BossCeilingWarning`을 통해 PlayerHUD 보스 이름에 표시한다. 보이는 것은 `ABossShieldDome` 천장 모드(`ConfigureBossCeilingField`)의 절차적 전깃줄 격자 + 깜빡이는 전기 아크이고, 감전 순간 `StrikeBossCeiling(위치)`로 낙뢰를 그린다. 보스 사망/리로드/EndPlay에 시각 액터와 신호를 정리한다.
- `ABossShieldDome`은 충돌 없는 표시만 맡는다. 배리어 중에는 `ConfigureBossShieldShell(보스, 메시 컴포넌트 이름)`으로 보스 스켈레탈 메시 사본 두 겹(보라 틴트 + 가산 림)이 매 프레임 포즈를 복사해 몸을 감싼다. HP 비율에 따라 자홍으로 바뀌며 피격 때 번쩍인다. 판정은 모양과 무관하게 몸 전체다. 체력의 단일 주인은 부착 스크립트 `Enemy/BossShield.lua`의 별도 ASC(`Combat.Set.Health/MaxHealth`)다. 골렘의 `OnMechaHit(damage, attacker, direction, position, ranged, attackId)` 래퍼가 배리어 중 피격을 돔으로 전달한다. **`ranged == true`이면서 공격자 ASC의 `mechaStaggerable`이 참인 검기만** `Combat.ApplyDamage`로 돔 HP를 깎는다. 근접·일반 총탄은 이펙트/소리만 나고, 공격자 UUID + attackId로 같은 웨이브 중복을 막는다. 몸은 OwnedTag `State.Invulnerable`로 다른 피해 경로도 막는다.
- 배리어는 75%·40% 체력 구간마다 한 번 우선 발동하며, 무작위 선택은 2페이즈에 더 잦다. 몽타주 기준 채널 1.1~7.1초, 폭발 8.0초, 종료 9.4초를 **`shieldSpeed`(1.3) 고정 배속**으로 돌려 양 페이즈 모두 약 4.6초 대응 시간을 준다. 시작부터 검기가 통한다. HP 7.5(기본 3단계 검기 1회 또는 2단계 2회)를 깨면 전용 ShieldBreak 0.9초 후 기존 GolemGroggy로 이어지고, 실패하면 구형 범위 폭발(비행 대상 포함)이 난다. 성공/취소/사망 모두 돔과 OwnedTag가 정리된다.
- 새 클립 제작: `python Tools/EnemyTest/anim_retarget/make_golem_attacks.py all` (`numpy` 필요). `airgrab`, `emproar`, `shieldchannel`, `shieldbreak` 개별 선택도 지원한다. 상단 시각 상수와 BossGolem CONFIG를 함께 고친다. 기존 제작 스크립트가 없는 체크아웃에서 복원한 도구이므로 과거 공격 바이너리는 덮어쓰지 않는다.

- 적이 공격 *마무리 동작(recover)* 중에 경직되면 남은 마무리 시간 없이 경직이 풀리는 대로 다시 움직인다 (이전엔 마무리 시간을 다 채웠다). 예고(windup) 중 경직은 이전처럼 `recover`초 동안 멈춘다.
- `RangedToiletMech`는 좌우 총구 줄이 몸 중심에서 ±0.8m, 탄 판정 반경이 0.6m라 가만히 선 대상은 맞지 않는다 (전환 전부터 있던 동작).
