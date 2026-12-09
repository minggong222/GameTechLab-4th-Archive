<h1 align="center">2D World to 3D World</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 02</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

화면에 출력된 프리미티브를 직접 선택하고 움직일 수 있는 3D 에디터입니다. 좌표 변환, 피킹, 카메라 조작을 렌더링과 한 흐름으로 연결했습니다.

[W02 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w02) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **좌표 변환** | 모델, 뷰, 투영 행렬을 적용해 3D 프리미티브를 화면에 표시합니다. |
| **레이 피킹** | 화면의 클릭 위치에서 월드 공간의 레이를 만들고 교차한 프리미티브를 찾습니다. |
| **기즈모 편집** | 선택한 오브젝트를 이동·회전·스케일 조작과 카메라 관찰로 검증합니다. |
| **씬 데이터** | 씬의 오브젝트를 보존하고 다시 열 수 있도록 저장과 읽기 흐름을 다룹니다. |

## 동작 흐름

1. 입력
2. 카메라·뷰 갱신
3. 화면 좌표에서 피킹 레이 생성
4. 오브젝트 선택 및 트랜스폼 변경
5. 갱신된 행렬로 렌더링

**따라갈 코드**  
[UGizmo.cpp](Week02_BasicEngine/Week02_BasicEngine/UGizmo.cpp) · [FMatrix.cpp](Week02_BasicEngine/Week02_BasicEngine/FMatrix.cpp) · [UPicking.cpp](Week02_BasicEngine/Week02_BasicEngine/UPicking.cpp) · [URenderer.cpp](Week02_BasicEngine/Week02_BasicEngine/URenderer.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. 프로젝트의 플랫폼 도구 집합은 `v145`입니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week02.git
cd TechLab-Week02
```

1. [Week02_BasicEngine.slnx](Week02_BasicEngine/Week02_BasicEngine.slnx)를 열고 `Debug | x64`로 빌드한 뒤 `Week02_BasicEngine`을 실행합니다.
2. [Default.Scene](Week02_BasicEngine/Default.Scene)을 열고 프리미티브를 클릭한 뒤 기즈모로 이동·회전·크기를 조절해 보세요.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week02/blob/feat/renderer/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 02주차 프로젝트 |
| 해당 주차 커밋 작성자 표기 | 김민곤, 조혁, LEE GIHYUN, taehun01 |
| 김민곤 작업 | MVP 렌더링, 오브젝트 피킹과 트랜스폼 기즈모 |
| 기준 브랜치 | [feat/renderer](https://github.com/minggong222/TechLab-Week02/tree/feat/renderer) |

[원본 저장소](https://github.com/TechLabWeek2/Week2)
