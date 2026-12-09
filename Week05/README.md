<h1 align="center">Brute Force Competition</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 05</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

수만 개의 정적 메시가 배치된 씬에서 프레임과 피킹 비용을 낮추는 최적화 프로젝트입니다. 최적화 전후는 동일한 카메라 위치와 씬에서 비교할 수 있습니다.

[W05 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w05) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **임포스터 LOD** | 멀리 있는 메시를 베이크한 이미지로 표현하고, 관찰 방향에 따라 임포스터 뷰를 선택합니다. |
| **렌더 상태 정렬** | 정렬을 통해 비슷한 렌더 상태의 드로우를 연달아 처리하고, 상태와 상수 버퍼 관리 구조를 활용합니다. |
| **프로파일링·피킹** | 프레임과 피킹을 따로 관찰해 렌더 제출 비용과 마우스 선택 비용을 구분합니다. |

## 동작 흐름

1. 씬과 카메라 고정
2. 가시성 및 거리 평가
3. 메시 또는 임포스터 선택
4. 렌더 목록 정렬 및 제출
5. 프레임/피킹 시간 비교

**따라갈 코드**  
[ImpostorShader.hlsl](Assets/Shaders/ImpostorShader.hlsl) · [ConstantBufferRing.cpp](Source/Engine/Renderer/ConstantBufferRing.cpp) · [GraphicsStateCache.cpp](Source/Engine/Renderer/GraphicsStateCache.cpp)

## 빌드 및 실행

**준비 환경**  
Windows의 Visual Studio C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. Premake 실행 파일은 저장소 루트에 포함되어 있습니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week05.git
cd TechLab-Week05
```

1. 저장소 루트에서 `.\premake5.exe vs2022`로 솔루션을 생성합니다. 생성된 `GameTechLabWeek5` 솔루션에서 시작 프로젝트 `GameTechlabWeek5`를 빌드하고 F5로 실행합니다.
2. 같은 씬과 카메라에서 렌더링을 관찰합니다. 카메라를 멀리 움직여 임포스터 전환을 보고, 반복 클릭으로 피킹 경로를 확인합니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week05/blob/development/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 05주차 6팀 |
| 해당 주차 커밋 작성자 표기 | 김민곤, 권혜원, tiresomenist, DonghyeonKwon |
| 김민곤 작업 | 임포스터 LOD와 렌더 상태 정렬 |
| 기준 브랜치 | [development](https://github.com/minggong222/TechLab-Week05/tree/development) |

[원본 저장소](https://github.com/tiresomenist/GameTechLabWeek5)
