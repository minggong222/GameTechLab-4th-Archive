<h1 align="center">Dance of the Dust · Particle Editor</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 12</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

이미터와 모듈을 편집하면서 입자의 동작을 미리 보는 Hitori 프로젝트입니다. 입자가 생성되고 이동하다 소멸하는 과정과, 스프라이트를 GPU에 제출하는 경로를 함께 볼 수 있습니다.

[W12 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w12) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **이미터와 모듈** | 스폰, 수명, 속도, 크기 등을 조합해 입자 동작을 제어합니다. |
| **편집과 미리보기** | 모듈 옵션, 텍스처 미리보기, Undo/Redo, 통계를 에디터에서 확인합니다. |
| **스프라이트 렌더링** | 활성 입자의 정점 데이터를 동적 버퍼로 보내고, 알파 블렌딩으로 씬에 합성합니다. |

## 동작 흐름

1. 파티클 시스템 열기
2. 이미터·모듈 설정
3. 스폰 및 Tick에서 입자 갱신
4. 동적 렌더 데이터 구성
5. 뷰포트에서 합성·통계 확인

**따라갈 코드**  
[ParticleSubUVShader.hlsl](Resources/Shader/ParticleSubUVShader.hlsl) · [ParticleSystemComponent.cpp](Source/Runtime/Components/ParticleSystemComponent.cpp) · [ParticleSystemEditorPanel.cpp](Source/Editor/ParticleEditor/ParticleSystemEditorPanel.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. 프로젝트 생성기는 `Setup` 폴더에 있습니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week12.git
cd TechLab-Week12
```

1. 저장소 루트에서 `.\Setup\SlnGenerator.bat`을 실행합니다. [Hitori.slnx](Hitori.slnx)를 열고 `Debug | x64`의 `HitoriEditor`를 빌드해 실행합니다.
2. [ParticleTest.scene](Assets/Scenes/ParticleTest.scene)을 열고 파티클 에셋을 편집합니다. 초기 크기·수명·속도를 하나씩 바꿔 미리보기와 통계에서 차이를 확인합니다.

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 12주차 3팀 |
| 해당 주차 커밋 작성자 표기 | 김민곤, 김영균, 권혜원, HYOJEONGYANG |
| 김민곤 작업 | 파티클 에디터 편집과 스프라이트 렌더링 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week12/tree/main) |

[원본 저장소](https://github.com/Kimyoungkyun-jg/week12team3)
