<h1 align="center">Krafton Jungle Game Tech Lab 4기</h1>

<p align="center"><strong>김민곤 · 게임 엔진 프로젝트 아카이브</strong></p>

<p align="center">
  C++ · Direct3D 11 · HLSL · Dear ImGui · Lua · PhysX<br>
  2026년 9월–12월
</p>

<p align="center">
  <a href="#하이라이트">하이라이트</a> ·
  <a href="#주차별-목차">주차별 목차</a> ·
  <a href="#저장소-사용법">저장소 사용법</a>
</p>

2D 생존 게임과 기초 3D 에디터에서 시작해 조명, 애니메이션, 물리, 지형을 구현하고 자체 엔진 게임을 제작한 기록입니다. 각 주차에서 다룬 기능과 동작 흐름, 빌드 방법은 해당 폴더의 README에서 볼 수 있습니다.

[NogEngine 통합 엔진](https://github.com/minggong222/NogEngine) · [엔진 설계 문서](https://github.com/minggong222/NogEngine/blob/main/Docs/Portfolio.md) · [주차별 학습 노트](https://minggong222.github.io/nogengine-study-notes/#keyword-index)

## 하이라이트

| 주제 | 동작 | 핵심 코드 |
| --- | --- | --- |
| **PIE** · W06 | 활성 뷰포트를 편집 상태에서 플레이 화면으로 전환하고, 정지 시 실행 세션의 수명을 정리합니다. | [PIEViewAdapter.cpp](./Week06/Source/Editor/Viewports/PIEViewAdapter.cpp) |
| **쿼드트리 섀도 아틀라스** · W08 | 광원별 섀도 맵에 공간을 배정하고 하나의 아틀라스에 배치합니다. | [QuadTree.cpp](./Week08/Source/Runtime/Math/QuadTree.cpp) |
| **화면 공간 데칼** · W10 | 데칼 투영을 렌더 패스로 연결하고 사각형 영역으로 처리 범위를 제한합니다. | [DecalRenderer.cpp](./Week10/Source/Runtime/Render/DecalRenderer.cpp) |
| **애니메이션 블렌딩** · W11 | BlendSpace1D가 연속적인 입력값을 받아 시퀀스 포즈를 혼합합니다. | [AnimNode_BlendSpacePlayer.cpp](./Week11/Source/Runtime/Animation/AnimNode_BlendSpacePlayer.cpp) |
| **파티클 편집** · W12 | 이미터와 모듈을 미리보기에서 편집하고 통계를 확인합니다. | [ParticleSystemEditorPanel.cpp](./Week12/Source/Editor/ParticleEditor/ParticleSystemEditorPanel.cpp) |
| **PhysX 차량** · W13 | 차량을 물리 씬에 등록하고 바퀴와 서스펜션 상태를 시뮬레이션에 연결합니다. | [VehicleInstance.cpp](./Week13/Source/Runtime/Physics/VehicleInstance.cpp) |
| **지형 LOD 인스턴싱** · W14 | 같은 LOD의 섹션을 인스턴싱하고, LOD 변경 시 섹션 데이터를 갱신합니다. | [LandscapeRender.cpp](./Week14/Source/Runtime/Landscape/LandscapeRender.cpp) |

## 주차별 목차

| 주차 | 주제 | 폴더 |
| --- | --- | --- |
| 01 | 2D 생존 게임 | [Week01](./Week01) · 코드 · 상세 README |
| 02 | 3D 엔진과 기즈모 | [Week02](./Week02) · 코드 · 상세 README |
| 03 | 텍스처와 와이어프레임 | [Week03](./Week03) · 코드 · 상세 README |
| 04 | OBJ와 다중 뷰포트 | [Week04](./Week04) · 주차 소개 · 🔒 코드 비공개 |
| 05 | 렌더링 최적화 | [Week05](./Week05) · 코드 · 상세 README |
| 06 | Play in Editor | [Week06](./Week06) · 코드 · 상세 README |
| 07 | 포워드 라이팅 | [Week07](./Week07) · 코드 · 상세 README |
| 08 | 그림자와 섀도 아틀라스 | [Week08](./Week08) · 코드 · 상세 README |
| 09 | Lua 게임플레이와 카메라 | [Week09](./Week09) · 코드 · 상세 README |
| 10 | FBX와 투영 데칼 | [Week10](./Week10) · 코드 · 상세 README |
| 11 | 스켈레탈 애니메이션 | [Week11](./Week11) · 코드 · 상세 README |
| 12 | 파티클 에디터 | [Week12](./Week12) · 코드 · 상세 README |
| 13 | PhysX와 피사계 심도 | [Week13](./Week13) · 코드 · 상세 README |
| 14 | 지형과 내비게이션 | [Week14](./Week14) · 코드 · 상세 README |
| 15 | 최종 게임 | [Week15](./Week15) · 주차 소개 · 🔒 코드 비공개 |
| 15+ | 엔진 문서화 | [Week15Plus](./Week15Plus) · 엔진 설계와 API 문서 안내 |

## 주차별 수행 내역

### [Week01 · 2D 생존 게임](./Week01)

사방에서 밀려오는 적을 피해 제한 시간까지 생존하는 2D 탑다운 로그라이트입니다. 이동과 조준을 동시에 처리하고, 전투 중 모은 경험치로 무기와 능력치를 강화합니다.

이동·조준 · 성장 · 게임 상태

### [Week02 · 3D 엔진과 기즈모](./Week02)

화면에 출력된 프리미티브를 직접 선택하고 움직일 수 있는 3D 에디터입니다. 좌표 변환, 피킹, 카메라 조작을 렌더링과 한 흐름으로 연결했습니다.

좌표 변환 · 레이 피킹 · 기즈모 편집 · 씬 데이터

### [Week03 · 텍스처와 와이어프레임](./Week03)

3D 에디터에서 텍스처와 디버그 뷰를 함께 다루는 프로젝트입니다. 텍스처 아틀라스 좌표와 화면 정렬 빌보드를 살펴보고, 와이어프레임과 배치 라인으로 장면의 구조를 확인할 수 있습니다.

텍스처·빌보드 · 와이어프레임·BatchLine · 씬 편집

### [Week04 · OBJ와 다중 뷰포트](./Week04)

OBJ 모델을 읽어 엔진의 정적 메시로 다루는 에셋 워크플로 프로젝트입니다. 콘텐츠 브라우저에서 에셋을 찾고, 모델을 미리 보거나 씬에 배치한 뒤 여러 뷰포트로 확인합니다.

OBJ·StaticMesh · 콘텐츠 브라우저 · 다중 뷰포트

### [Week05 · 렌더링 최적화](./Week05)

수만 개의 정적 메시가 배치된 씬에서 프레임과 피킹 비용을 낮추는 최적화 프로젝트입니다. 최적화 전후는 동일한 카메라 위치와 씬에서 비교할 수 있습니다.

임포스터 LOD · 렌더 상태 정렬 · 프로파일링·피킹

### [Week06 · Play in Editor](./Week06)

에디터에서 편집한 씬을 그대로 플레이 테스트할 수 있게 만든 Hitori 프로젝트입니다. 편집·실행 월드의 수명과 뷰포트 연결을 다루며, 06+에서는 깊이 버퍼를 읽는 안개 후처리를 다룹니다.

PIE 세션 · 실행 월드·시작 위치 · 안개 후처리

### [Week07 · 포워드 라이팅](./Week07)

정적 메시의 조명을 구현하는 Hitori 렌더링 프로젝트입니다. 스포트라이트의 광원 방향과 범위를 조절하고, 노멀 맵이 표면의 조명 반응을 어떻게 바꾸는지 확인할 수 있습니다.

광원 컴포넌트 · Forward Shading · 노멀 매핑

### [Week08 · 그림자와 섀도 아틀라스](./Week08)

여러 광원의 그림자를 씬에 적용하는 Hitori 렌더링 프로젝트입니다. 광원 시점에서 깊이를 먼저 기록하고, 조명 패스에서 그 깊이와 비교해 그림자 여부를 판단합니다.

섀도 맵 · 아틀라스·캐싱 · 그림자 품질

### [Week09 · Lua 게임플레이와 카메라](./Week09)

캐릭터를 선택하고 도로와 철로를 건너며 점수를 올리는 3D 게임 프로젝트입니다. Lua로 맵과 차량·기차의 흐름을 제어하고, 카메라 전환과 효과를 게임 이벤트에 연결합니다.

Lua 게임플레이 · 충돌과 게임 상태 · 카메라 연출

### [Week10 · FBX와 투영 데칼](./Week10)

FBX에서 스켈레탈 메시를 불러오는 경로와 3D 씬에 텍스처를 투영하는 데칼 경로를 함께 다룬 프로젝트입니다. 캐릭터의 본과 가중치 데이터, 데칼의 투영 범위와 렌더링 순서를 코드로 확인할 수 있습니다.

FBX 임포트 · 투영 데칼 · 출력 영역과 페이드

### [Week11 · 스켈레탈 애니메이션](./Week11)

FBX 애니메이션을 재생·혼합해 캐릭터 동작을 만드는 Hitori 프로젝트입니다. 뷰어에서 애니메이션을 확인하고, 애니메이션 그래프에서 속력과 동작 상태에 따른 포즈를 평가합니다.

시퀀스와 재생 · 포즈 블렌딩 · 상태·이벤트

### [Week12 · 파티클 에디터](./Week12)

이미터와 모듈을 편집하면서 입자의 동작을 미리 보는 Hitori 프로젝트입니다. 입자가 생성되고 이동하다 소멸하는 과정과, 스프라이트를 GPU에 제출하는 경로를 함께 볼 수 있습니다.

이미터와 모듈 · 편집과 미리보기 · 스프라이트 렌더링

### [Week13 · PhysX와 피사계 심도](./Week13)

PhysX 물리와 피사계 심도를 다루는 Hitori 프로젝트입니다. 래그돌의 관절 제약과 차량의 바퀴·서스펜션 움직임을 물리 씬에서 확인하고, 카메라 초점과 조리개를 바꿔 화면 효과를 비교할 수 있습니다.

Physics Asset과 래그돌 · PhysX 차량 · 피사계 심도

### [Week14 · 지형과 내비게이션](./Week14)

높이맵으로 지형을 만들고 지형 위에서 이동할 경로를 찾는 크리스 엔진 프로젝트입니다. 지형 편집, 렌더링 LOD, 물리 충돌, NavMesh를 같은 샘플 씬에서 확인할 수 있습니다.

지형 편집과 재질 · 렌더링 LOD · 충돌과 경로 탐색

### [Week15 · 최종 게임](./Week15)

자체 크리스 엔진으로 제작한 최종 게임 프로젝트입니다. Lua의 전투 규칙과 적 행동, 보스 전투, 메카 강하 시네마틱을 에디터와 독립 실행 런타임에서 확인할 수 있습니다.

전투와 적 AI · 캐릭터와 피드백 · 시네마틱과 독립 실행

## 저장소 사용법

이 아카이브의 공개 프로젝트는 주차별 미러의 포트폴리오 브랜치를 하위 폴더로 합쳤습니다. 통합에 사용한 원본 커밋과 작성자 정보는 Git 이력에서 확인할 수 있습니다. 각 주차에는 자체 빌드 설정과 실행 절차가 있습니다.

하나의 주차만 실행할 때는 해당 README에 있는 개별 미러의 복제 명령을 사용하면 됩니다. 전체 아카이브를 받을 때는 Git LFS를 설치하고 아래와 같이 복제합니다.

```powershell
git lfs install
git clone --recurse-submodules https://github.com/minggong222/GameTechLab-4th-Archive.git
cd GameTechLab-4th-Archive
git lfs pull
```

04·15주차는 공개 소개를 읽을 수 있으며, 소스와 상세 README는 권한이 있는 계정에서 각 비공개 미러로 열 수 있습니다.
