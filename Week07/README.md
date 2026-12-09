<h1 align="center">Let There Be Light</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 07</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

정적 메시의 조명을 구현하는 Hitori 렌더링 프로젝트입니다. 스포트라이트의 광원 방향과 범위를 조절하고, 노멀 맵이 표면의 조명 반응을 어떻게 바꾸는지 확인할 수 있습니다.

[W07 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w07) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **광원 컴포넌트** | 광원의 색과 세기, 스포트라이트의 원뿔 범위를 씬에 배치하고 조정합니다. |
| **Forward Shading** | 메시에 재질과 광원 파라미터를 바인딩하여 정점·픽셀 셰이딩에서 조명을 계산합니다. |
| **노멀 매핑** | 텍스처에서 읽은 탄젠트 공간 노멀을 사용해 메시의 표면 디테일을 표현합니다. |

## 동작 흐름

1. 에디터에서 광원 배치
2. 씬의 광원 파라미터 수집
3. 머티리얼·노멀 맵 바인딩
4. 셰이더에서 조명 계산
5. 뷰포트 갱신

**따라갈 코드**  
[StaticMeshShader.hlsl](Resources/Shader/StaticMeshShader.hlsl) · [DirectionalLight.cpp](Source/Runtime/Engine/DirectionalLight.cpp) · [SpotLightComponent.cpp](Source/Runtime/Components/SpotLightComponent.cpp) · [LightComponentBase.h](Source/Runtime/Components/LightComponentBase.h)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week07.git
cd TechLab-Week07
```

1. 루트의 `.\SlnGenerator.bat`으로 프로젝트를 갱신합니다. [Hitori.slnx](Hitori.slnx)에서 `Debug | x64`의 `HitoriEditor`를 빌드하고 실행합니다.
2. [SpotLightTest.scene](Scenes/SpotLightTest.scene)에서 광원의 방향·범위를 바꿔 보세요. [LightCullingStress.scene](Scenes/LightCullingStress.scene)에서는 다수 광원이 배치된 상태를 확인할 수 있습니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week07/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 07주차 6팀 |
| 제출 자료에서 확인한 팀원 | 김민곤, 고준원, 김경재, 이민규 |
| 김민곤 작업 | 노멀 매핑과 스포트라이트 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week07/tree/main) |

[원본 저장소](https://github.com/minggong222/week7_team6)
