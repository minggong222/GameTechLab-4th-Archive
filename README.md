<h1 align="center">DOF² · Physics, Vehicles and Focus</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 13</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

PhysX 물리와 피사계 심도를 다루는 Hitori 프로젝트입니다. 래그돌의 관절 제약과 차량의 바퀴·서스펜션 움직임을 물리 씬에서 확인하고, 카메라 초점과 조리개를 바꿔 화면 효과를 비교할 수 있습니다.

[W13 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w13) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **Physics Asset과 래그돌** | 스켈레톤 본마다 물리 바디를 두고 관절 제약을 연결합니다. 디버그 표시로 바디와 제약을 확인합니다. |
| **PhysX 차량** | 조향, 변속·후진, 서스펜션과 접지 결과를 물리 씬과 차량 액터 사이에서 주고받습니다. |
| **피사계 심도** | 카메라 초점 거리와 조리개에 따라 앞·뒤의 흐림을 조절합니다. |

## 동작 흐름

1. 물리 에셋·차량 씬 열기
2. PhysX 씬에 바디와 차량 등록
3. 고정 스텝에서 접지·관절 계산
4. 본·휠 변환 동기화
5. 렌더링 및 초점 비교

**따라갈 코드**  
[PhysicsAsset.cpp](Source/Runtime/Physics/PhysicsAsset.cpp) · [PhysicsScene.cpp](Source/Runtime/Physics/PhysicsScene.cpp) · [VehicleInstance.cpp](Source/Runtime/Physics/VehicleInstance.cpp) · [VehicleMovementComponent.cpp](Source/Runtime/Components/VehicleMovementComponent.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드, Windows SDK, FBX SDK 2020.3.11이 필요합니다. 복제 후 ImGui 서브모듈을 초기화합니다.

```powershell
git clone --recurse-submodules https://github.com/minggong222/TechLab-Week13.git
cd TechLab-Week13
```

1. [FBX SDK 설정 안내](Setup/README_FBX.md)에 따라 `.\Setup\SetupFbxSdk.bat`을 먼저 실행하고 `.\SlnGenerator.bat`으로 [Hitori.slnx](Hitori.slnx)를 생성합니다. `Debug | x64`의 `HitoriEditor`를 실행합니다.
2. [래그돌](Scenes/Demo_Physics_2_HangingRagdoll.scene), [차량](Scenes/Demo_Vehicle_1_HighSpeed.scene), [피사계 심도](Scenes/DOFShowcase.scene) 씬을 번갈아 열어 확인합니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week13/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 13주차 3팀 |
| 해당 주차 커밋 작성자 표기 | 김민곤, LEE GIHYUN, 2eelee, youngho, YOO HYUN SEO |
| 김민곤 작업 | PhysX 차량과 D6 래그돌 제약 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week13/tree/main) |

[원본 저장소](https://github.com/bigeaglesman/Week13_Team3)
