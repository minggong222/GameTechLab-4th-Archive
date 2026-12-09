<h1 align="center">Editor Mode · Play in Editor · Fog</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 06</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

에디터에서 편집한 씬을 그대로 플레이 테스트할 수 있게 만든 Hitori 프로젝트입니다. 편집·실행 월드의 수명과 뷰포트 연결을 다루며, 06+에서는 깊이 버퍼를 읽는 안개 후처리를 다룹니다.

[W06 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w06) · [W06+ 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w06-plus) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **PIE 세션** | 편집 상태에서 Play를 시작하고 일시정지하거나 중지합니다. 활성 뷰포트에서 바로 플레이할 수 있습니다. |
| **실행 월드·시작 위치** | 액터와 컴포넌트가 실행 월드에서 갱신되고, PlayerStart가 플레이 시작 위치를 지정합니다. |
| **안개 후처리** | 06+ 과제에서는 Scene Depth, 거리·높이 안개, 전체 화면 합성을 다룹니다. |

## 동작 흐름

1. Play 입력
2. 실행 월드 준비
3. PlayerStart 배치
4. 활성 뷰포트가 플레이 화면 표시
5. 프레임 갱신
6. Stop에서 실행 세션 정리

**따라갈 코드**  
[PlayerStart.cpp](Source/Runtime/Engine/PlayerStart.cpp) · [FogRenderer.cpp](Source/Runtime/Rendering/FogRenderer.cpp) · [PIEViewAdapter.cpp](Source/Editor/Viewports/PIEViewAdapter.cpp) · [EditorApplication.cpp](Source/Editor/Application/EditorApplication.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week06.git
cd TechLab-Week06
```

1. 루트의 `.\SlnGenerator.bat`을 실행한 뒤 [Hitori.slnx](Hitori.slnx)를 엽니다. `Debug | x64`에서 `HitoriEditor`를 시작 프로젝트로 선택하고 실행합니다.
2. [테스트 씬](Scenes/test.scene)을 열고 에디터 상단에서 Play, Pause, Stop을 차례로 눌러 월드와 뷰포트 전환을 확인합니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week06/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 06주차 2팀 |
| 제출 자료에서 확인한 팀원 | 김민곤, 이경호, 유채영, 신용준 |
| 김민곤 작업 | Play in Editor, 활성 뷰포트 실행, PlayerStart, 높이 안개 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week06/tree/main) |

[원본 저장소](https://github.com/dlrudgh07/week6_team2)
