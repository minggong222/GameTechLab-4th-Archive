<h1 align="center">Let’s Go, Move! · Skeletal Animation</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 11</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

FBX 애니메이션을 재생·혼합해 캐릭터 동작을 만드는 Hitori 프로젝트입니다. 뷰어에서 애니메이션을 확인하고, 애니메이션 그래프에서 속력과 동작 상태에 따른 포즈를 평가합니다.

[W11 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w11) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **시퀀스와 재생** | 시퀀스 뷰어에서 타임라인과 포즈를 확인하고, 본 선택과 스키닝 결과를 점검합니다. |
| **포즈 블렌딩** | SequencePlayer, TwoWayBlend, BlendSpace1D 노드로 정지·걷기·달리기 포즈를 섞습니다. |
| **상태·이벤트** | 애니메이션 상태에 따라 전환 규칙을 실행하고, Notify로 특정 시점의 이벤트를 전달합니다. |

## 동작 흐름

1. 애니메이션과 스켈레톤 로드
2. 속력·상태를 그래프 입력으로 전달
3. 시퀀스 샘플링·포즈 혼합
4. 스키닝
5. 화면과 뷰어에서 결과 확인

**따라갈 코드**  
[AnimInstance.cpp](Source/Runtime/Animation/AnimInstance.cpp) · [AnimNode_TwoWayBlend.cpp](Source/Runtime/Animation/AnimNode_TwoWayBlend.cpp) · [AnimNode_BlendSpacePlayer.cpp](Source/Runtime/Animation/AnimNode_BlendSpacePlayer.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드, Windows SDK, Git LFS가 필요합니다. 서브모듈과 LFS 콘텐츠를 가져옵니다.

```powershell
git clone --recurse-submodules https://github.com/minggong222/TechLab-Week11.git
cd TechLab-Week11
git lfs pull
```

1. `.\SlnGenerator.bat`으로 프로젝트를 생성하고 [Hitori.slnx](Hitori.slnx)의 `HitoriEditor`를 `Debug | x64`로 빌드해 실행합니다.
2. [LayerAnimTest.scene](Assets/Scenes/LayerAnimTest.scene)을 열고 캐릭터의 애니메이션 그래프와 시퀀스 뷰어를 확인합니다. 속도 입력을 바꿔 BlendSpace의 결과를 비교합니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week11/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 11주차 프로젝트 |
| 해당 주차 커밋 작성자 표기 | 김민곤, jeongjun, Jonggon Kim, chsportfor |
| 김민곤 작업 | BlendSpace1D, TwoWayBlend, 애니메이션 뷰어 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week11/tree/main) |

[원본 저장소](https://github.com/songkuk1/GameTechLabWeek11)
