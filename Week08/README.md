<h1 align="center">Where There Is Light, There Is Also Shadow</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 08</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

여러 광원의 그림자를 씬에 적용하는 Hitori 렌더링 프로젝트입니다. 광원 시점에서 깊이를 먼저 기록하고, 조명 패스에서 그 깊이와 비교해 그림자 여부를 판단합니다.

[W08 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w08) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **섀도 맵** | 광원에 맞는 투영으로 깊이를 기록하고 그림자를 드리우는 오브젝트와 받는 오브젝트를 구분합니다. |
| **아틀라스·캐싱** | 쿼드트리로 여러 섀도 맵 영역을 한 텍스처에 배치하고 캐싱 경로를 다룹니다. |
| **그림자 품질** | Depth Bias와 필터링을 사용해 표면에 생기는 그림자 노이즈와 가장자리 품질을 조정합니다. |

## 동작 흐름

1. 광원과 그림자 대상 수집
2. 섀도 아틀라스 영역 배정
3. 광원 시점 깊이 출력
4. 조명에서 깊이 비교와 필터링
5. 그림자 반영

**따라갈 코드**  
[QuadTree.cpp](Source/Runtime/Math/QuadTree.cpp) · [ShadowPreview.hlsl](Resources/Shader/ShadowPreview.hlsl) · [LightRenderData.h](Source/Runtime/Render/LightRenderData.h)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. 복제 후 ImGui 서브모듈을 초기화합니다.

```powershell
git clone --recurse-submodules https://github.com/minggong222/TechLab-Week08.git
cd TechLab-Week08
```

1. 루트의 `.\SlnGenerator.bat`을 실행합니다. [Hitori.slnx](Hitori.slnx)를 열어 `Debug | x64`의 `HitoriEditor`를 빌드하고 실행합니다.
2. [광원별 그림자](Scenes/Demo_1_LightTypes.scene), [Caster/Receiver](Scenes/Demo_2_CastReceive.scene), [PCF/PCSS](Scenes/Demo_5_PCF_PCSS.scene)를 열어 설정별 차이를 비교합니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week08/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 08주차 7팀 |
| 해당 주차 커밋 작성자 표기 | 김민곤, kimyoungkyun, SeokwonPark, kai011x |
| 김민곤 작업 | 쿼드트리 섀도 아틀라스와 캐싱 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week08/tree/main) |

[원본 저장소](https://github.com/Kimyoungkyun-jg/week8team7)
