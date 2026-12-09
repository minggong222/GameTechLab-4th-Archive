<h1 align="center">Final Game · Combat and Cinematics</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 15</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

자체 크리스 엔진으로 제작한 최종 게임 프로젝트입니다. Lua의 전투 규칙과 적 행동, 보스 전투, 메카 강하 시네마틱을 에디터와 독립 실행 런타임에서 확인할 수 있습니다.

[W15 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w15) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **전투와 적 AI** | Lua 전투 로직을 GAS 기반 흐름으로 연결하고, 적과 보스의 행동, 피격·스턴 상태를 처리합니다. |
| **캐릭터와 피드백** | 애니메이션과 GPU 스키닝, HUD와 사운드를 전투 이벤트와 연결합니다. |
| **시네마틱과 독립 실행** | 메카 강하 연출, 레터박스와 UI 전환을 구성하고 독립 실행용 프로젝트를 패키징합니다. |

## 동작 흐름

1. 프로젝트와 시작 씬 로드
2. 플레이어·HUD 초기화
3. 입력과 적 AI가 전투 상태 갱신
4. 보스 또는 메카 이벤트로 시네마틱 전환
5. 게임 흐름 복귀

**따라갈 코드**  
[BossRobot.lua](DefaultProject/Content/Scripts/Enemy/BossRobot.lua) · [EnemyCore.lua](DefaultProject/Content/Scripts/Enemy/EnemyCore.lua) · [MechaDrop.lua](DefaultProject/Content/Scripts/Mecha/MechaDrop.lua) · [PlayerHUD.lua](DefaultProject/Content/Scripts/Player/PlayerHUD.lua)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. 이 미러의 복제와 빌드는 접근 권한이 있는 계정에서 진행합니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week15.git
cd TechLab-Week15
```

1. `.\SlnGenerator.bat`으로 `Kurisu.slnx`를 생성하고 `Release | x64`의 `KurisuEditor`를 빌드합니다. [DefaultProject.kproject](DefaultProject/DefaultProject.kproject)를 열고 기본 프로젝트를 실행합니다. 독립 실행 파일은 `.\Setup\Packaging\Package.bat Release ".\DefaultProject\DefaultProject.kproject"`로 패키징합니다.
2. [DropZoneMain.scene](DefaultProject/Content/Scenes/DropZoneMain.scene), [보스 씬](DefaultProject/Content/Scenes/DropZoneBoss.scene), [메카 강하 테스트](DefaultProject/Content/Scenes/MechaFallCutsceneTest.scene)에서 전투와 시네마틱을 확인합니다. 기본 프로젝트 패키지의 실행 파일은 `DefaultProject/Build/Package/DefaultProject/KurisuGame.exe`입니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week15/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 15주차 2팀 |
| 확인한 참여자 | 김민곤, 이재용, Yoon |
| 김민곤 작업 | Lua 전투 로직의 GAS 전환과 메카 시네마틱 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week15/tree/main) |

[원본 저장소](https://github.com/minggong222/Techlab4_Week15_Team2)
