<h1 align="center">Macaw · Texture and Wireframe</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 03</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

3D 에디터에서 텍스처와 디버그 뷰를 함께 다루는 프로젝트입니다. 텍스처 아틀라스 좌표와 화면 정렬 빌보드를 살펴보고, 와이어프레임과 배치 라인으로 장면의 구조를 확인할 수 있습니다.

[W03 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w03) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **텍스처·빌보드** | SubUV와 텍스처 아틀라스를 이용해 텍스처 일부를 매핑하고, 카메라를 향하는 사각형을 표시합니다. |
| **와이어프레임·BatchLine** | 오브젝트와 에디터 디버그 선을 구분해 표시하고, 라인 데이터를 묶어 제출합니다. |
| **씬 편집** | 그리드, AABB, 선택 테두리, 로컬·월드 기즈모 전환으로 편집 상태를 확인합니다. |

## 동작 흐름

1. 씬 갱신
2. 메시·빌보드용 정점 수집
3. 재질과 파이프라인 선택
4. 불투명 장면 출력
5. 와이어프레임 및 디버그 라인 표시

**따라갈 코드**  
[BatchLine.hlsl](Content/Shader/BatchLine.hlsl) · [EditorViewport.cpp](Render/EditorView/EditorViewport.cpp)

## 빌드 및 실행

**준비 환경**  
Windows의 C++ 빌드 도구, Windows SDK, Git, Premake 5가 필요합니다. 의존성은 저장소의 vcpkg 매니페스트와 고정된 기준 커밋을 사용합니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week03.git
cd TechLab-Week03
```

1. 저장소 루트에서 `.\Scripts\setup-deps.ps1`로 의존성을 준비하고, 설치한 Premake로 `premake5 vs2022`를 실행합니다. 생성된 솔루션에서 `Macaw`를 `Debug | x64`로 빌드하고 실행합니다.
2. 프리미티브를 선택해 테두리, AABB, 그리드와 라인 표시를 확인합니다. 뷰포트의 와이어프레임 표시와 기본 렌더링을 비교할 수 있습니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week03/blob/Develop/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 03주차 프로젝트 |
| 해당 주차 커밋 작성자 표기 | 김민곤, SeungBeom Kim, SeongminHwang, 김현준, CHOI KANG IN, kimpro4214, 권혜원 |
| 김민곤 작업 | 와이어프레임, BatchLine, AABB 표시 |
| 기준 브랜치 | [Develop](https://github.com/minggong222/TechLab-Week03/tree/Develop) |

[원본 저장소](https://github.com/Hminnim/Macaw)
