<h1 align="center">OBJ Import · StaticMesh · Multiple Viewports</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 04</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

OBJ 모델을 읽어 엔진의 정적 메시로 다루는 에셋 워크플로 프로젝트입니다. 콘텐츠 브라우저에서 에셋을 찾고, 모델을 미리 보거나 씬에 배치한 뒤 여러 뷰포트로 확인합니다.

[W04 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w04) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **OBJ·StaticMesh** | OBJ의 지오메트리와 재질 데이터를 엔진이 렌더링할 수 있는 정적 메시로 연결합니다. |
| **콘텐츠 브라우저** | 에셋을 목록으로 탐색하고 DDS 썸네일과 모델 뷰어로 내용을 확인합니다. |
| **다중 뷰포트** | 같은 씬을 다른 카메라에서 보고, 선택한 메시의 속성과 배치를 조정합니다. |

## 동작 흐름

1. 에셋 읽기
2. 메시·재질 변환
3. 콘텐츠 브라우저 표시
4. 씬에 정적 메시 할당
5. 뷰포트별 카메라로 렌더링

**따라갈 코드**  
[StaticMesh.cpp](Week4/StaticMesh.cpp) · [FThumbnailManager.cpp](Week4/FThumbnailManager.cpp)

## 빌드 및 실행

**준비 환경**  
Windows의 Visual Studio C++ 데스크톱 개발 워크로드와 Windows SDK, Premake 5가 필요합니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week04.git
cd TechLab-Week04
```

1. 저장소 루트의 [premake5.lua](premake5.lua)를 기준으로 `premake5 vs2022`를 실행합니다. 생성된 Visual Studio 솔루션에서 `Week4`를 `Debug | x64`로 빌드하고 실행합니다.
2. 콘텐츠 브라우저에서 OBJ 에셋을 선택하고 모델을 미리 봅니다. 씬에 배치한 뒤 카메라를 바꾸거나 뷰포트를 나눠 결과를 확인합니다.

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 04주차 프로젝트 |
| 해당 주차 커밋 작성자 표기 | 김민곤, 구민상, 이승언, Sangyun Jeong |
| 김민곤 작업 | OBJ 뷰어, 콘텐츠 브라우저, DDS 썸네일 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week04/tree/main) |

[원본 저장소](https://github.com/grukall/Week4)
