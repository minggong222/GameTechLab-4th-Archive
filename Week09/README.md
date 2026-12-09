<h1 align="center">Crossy · Lua Gameplay and Cinematics</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 09</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

캐릭터를 선택하고 도로와 철로를 건너며 점수를 올리는 3D 게임 프로젝트입니다. Lua로 맵과 차량·기차의 흐름을 제어하고, 카메라 전환과 효과를 게임 이벤트에 연결합니다.

[W09 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w09) · [W09+ 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w09-plus) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **Lua 게임플레이** | 캐릭터 선택, 행 단위 맵 생성, 차량·기차 재사용, 점수와 재시작을 스크립트에서 처리합니다. |
| **충돌과 게임 상태** | 차량 충돌이나 카메라 뒤처짐에 따라 게임 상태와 UI, 효과음을 갱신합니다. |
| **카메라 연출** | 스프링 암, 플레이어 카메라 관리, 시네마틱 카메라, 전환과 셰이크를 다룹니다. |

## 동작 흐름

1. 캐릭터 선택
2. 맵 행·차량·기차 초기화
3. 이동과 전진 점수 갱신
4. 지난 행 회수 및 새 행 생성
5. 사망 처리 또는 R로 재시작

**따라갈 코드**  
[CineCameraActor.cpp](Source/Runtime/Camera/CineCameraActor.cpp) · [SpringArmComponent.cpp](Source/Runtime/Camera/SpringArmComponent.cpp) · [PlayerCameraManager.cpp](Source/Runtime/Camera/PlayerCameraManager.cpp) · [CollisionGeometry.cpp](Source/Runtime/Collision/CollisionGeometry.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. 복제 후 ImGui 서브모듈을 초기화합니다.

```powershell
git clone --recurse-submodules https://github.com/minggong222/TechLab-Week09.git
cd TechLab-Week09
```

1. `.\SlnGenerator.bat`을 실행하고 [Hitori.slnx](Hitori.slnx)에서 `HitoriEditor`를 `Debug | x64`로 빌드합니다. 독립 실행용 `HitoriGame`은 솔루션에서 빌드하거나 프로젝트 파일 생성 후 [BuildGame.bat](BuildGame.bat)을 사용합니다.
2. [0_Main_Game.scene](Scenes/0_Main_Game.scene)을 열고 PIE를 실행합니다. 좌우 키로 캐릭터를 고르고 Enter 또는 Space로 확정합니다. R로 다시 시작합니다. [맵과 실행 흐름 안내](Scenes/0_Main_Game_README.md)

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week09/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 09주차 6팀 |
| 제출 자료에서 확인한 팀원 | 김민곤, 유현서, 김경재, 현동윤 |
| 김민곤 작업 | 충돌 함수, 시네마틱 카메라와 셰이크 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week09/tree/main) |

[원본 저장소](https://github.com/minggong222/week9team6)
