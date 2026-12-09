<h1 align="center">Game Tech Lab W10 · FBX와 스키닝</h1>

<p align="center">FBX 스켈레탈 메시와 화면에 투영하는 데칼을 다루는 엔진입니다. FBX의 본과 가중치, 데칼 렌더 패스를 살펴볼 수 있습니다.</p>

<p align="center"><img alt="C++" src="https://img.shields.io/badge/C%2B%2B-175D87?style=flat-square"> <a href="https://github.com/minggong222/NogEngine">NogEngine 주차별 목차</a> · <a href="https://github.com/HyeokJo/Week10_Team01">원본 팀 저장소</a></p>

## 핵심 기능

| 분야 | 기능 | 학습 노트 |
| --- | --- | --- |
| **FBX와 스키닝** | FBX SDK · 스켈레탈 메시 · 본 계층/정점 가중치 · Reference Pose · CPU 스키닝 | [W10 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w10) |
| **데칼** | 투영 데칼 · 전용 셰이더/렌더 패스 · Fade In/Out · 수신 설정 · 렌더 통계 | [W10+ 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w10-plus) |

## 코드 둘러보기

- [SkeletalMesh.h](https://github.com/minggong222/NogEngine-Week10/blob/portfolio/Source/Runtime/Render/SkeletalMesh.h)
- [DecalRenderer.h](https://github.com/minggong222/NogEngine-Week10/blob/portfolio/Source/Runtime/Render/DecalRenderer.h)
- [DecalComponent.h](https://github.com/minggong222/NogEngine-Week10/blob/portfolio/Source/Runtime/Component/DecalComponent.h)
- [FbxInfo.h](https://github.com/minggong222/NogEngine-Week10/blob/portfolio/Source/Runtime/Asset/FbxImporter/FbxInfo.h)

## 프로젝트 열기

- Visual Studio 솔루션 [Hitori.slnx](https://github.com/minggong222/NogEngine-Week10/blob/portfolio/Hitori.slnx)
- [원본 README](https://github.com/minggong222/NogEngine-Week10/blob/development/README.md)
- [원본 소스 기준](https://github.com/HyeokJo/Week10_Team01/tree/development)
