<h1 align="center">Skeletal Mesh · Projected Decal</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 10</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

FBX에서 스켈레탈 메시를 불러오는 경로와 3D 씬에 텍스처를 투영하는 데칼 경로를 함께 다룬 프로젝트입니다. 캐릭터의 본과 가중치 데이터, 데칼의 투영 범위와 렌더링 순서를 코드로 확인할 수 있습니다.

[W10 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w10) · [W10+ 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w10-plus) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **FBX 임포트** | 본 계층, 스켈레탈 메시, 가중치, 레퍼런스 포즈를 엔진 데이터로 옮깁니다. |
| **투영 데칼** | 데칼 액터·컴포넌트를 배치하고, 투영 범위와 수신 메시를 선택하여 데칼 패스로 전달합니다. |
| **출력 영역과 페이드** | Scissor Rectangle과 투영 영역 판정으로 화면 범위를 제한하고, 페이드와 데칼 표시를 조정합니다. |

## 동작 흐름

1. FBX 로드 및 포즈 준비
2. 스켈레탈 메시 배치
3. 데칼 컴포넌트로 투영 범위 지정
4. 수신 메시를 데칼 패스에 제출
5. 화면 합성

**따라갈 코드**  
[SkeletalMesh.cpp](Source/Runtime/Render/SkeletalMesh.cpp) · [DecalRenderer.cpp](Source/Runtime/Render/DecalRenderer.cpp) · [DecalComponent.cpp](Source/Runtime/Component/DecalComponent.cpp) · [FbxImporter.cpp](Source/Runtime/Asset/FbxImporter/FbxImporter.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. 복제 후 ImGui 서브모듈을 초기화합니다.

```powershell
git clone --recurse-submodules https://github.com/minggong222/TechLab-Week10.git
cd TechLab-Week10
```

1. `.\SlnGenerator.bat`을 실행하고 [Hitori.slnx](Hitori.slnx)에서 `HitoriEditor`를 `Debug | x64`로 빌드해 실행합니다.
2. [FbxTestMap.scene](Assets/Scenes/FbxTestMap.scene)에서 메시를 확인합니다. [DecalProjectionTest.scene](Assets/Scenes/DecalProjectionTest.scene)에서는 투영 범위와 표면 반응을 비교할 수 있습니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week10/blob/development/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 10주차 1팀 |
| 제출 자료에서 확인한 팀원 | 김민곤, 김현규, 조혁, 권성욱 |
| 김민곤 작업 | FBX 임포트, 데칼 컴포넌트와 Scissor Rectangle |
| 기준 브랜치 | [development](https://github.com/minggong222/TechLab-Week10/tree/development) |

[원본 저장소](https://github.com/HyeokJo/Week10_Team01)
