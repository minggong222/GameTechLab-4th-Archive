<h1 align="center">Walk This Way · Terrain and Navigation</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 14</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

높이맵으로 지형을 만들고 지형 위에서 이동할 경로를 찾는 크리스 엔진 프로젝트입니다. 지형 편집, 렌더링 LOD, 물리 충돌, NavMesh를 같은 샘플 씬에서 확인할 수 있습니다.

[W14 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w14) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **지형 편집과 재질** | 스컬프트로 높이를 수정하고, 레이어 페인팅과 SplatMap 가중치로 표면 재질을 섞습니다. |
| **렌더링 LOD** | 섹션 단위 LOD를 선택하고 같은 LOD의 섹션을 인스턴싱합니다. 이웃 LOD 경계에서 생기는 틈을 다룹니다. |
| **충돌과 경로 탐색** | 높이필드 충돌과 Recast/Detour의 NavMesh를 사용해 이동 가능한 표면에서 경로를 찾습니다. |

## 동작 흐름

1. 높이맵 로드 또는 편집
2. 청크 메시·충돌 갱신
3. 카메라 기준 LOD 선택과 인스턴싱
4. NavMesh 생성
5. 경로 탐색과 이동

**따라갈 코드**  
[RecastNavMesh.cpp](Source/Runtime/Navigation/RecastNavMesh.cpp) · [LandscapeRender.cpp](Source/Runtime/Landscape/LandscapeRender.cpp) · [LandscapeComponent.cpp](Source/Runtime/Landscape/LandscapeComponent.cpp) · [LandscapeEdMode.h](Source/Editor/LandscapeEditor/LandscapeEdMode.h)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. Premake와 원본 빌드 스크립트는 저장소에 포함되어 있습니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week14.git
cd TechLab-Week14
```

1. `.\SlnGenerator.bat`을 실행해 `Kurisu.slnx`를 생성합니다. `Debug | x64`에서 `KurisuEditor`를 빌드하고 실행한 뒤 [DefaultProject.kproject](DefaultProject/DefaultProject.kproject)를 엽니다.
2. [LandscapeNavDemo.scene](DefaultProject/Content/Scenes/LandscapeNavDemo.scene)에서 지형을 확인하고 [NavMeshChaseDemo.scene](DefaultProject/Content/Scenes/NavMeshChaseDemo.scene)에서 경로 탐색을 살펴봅니다. 카메라 거리와 편집 브러시를 바꿔 LOD와 지형 갱신을 비교합니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week14/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 14주차 3팀 |
| 해당 주차 커밋 작성자 표기 | 김민곤, Sanghyeon Kim, CHOI KANG IN, Jaeho Yi |
| 김민곤 작업 | 지형 스컬프트·페인팅과 LOD별 인스턴싱 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week14/tree/main) |

[원본 저장소](https://github.com/akghxhs55/Techlab4_Week14_Team3)
