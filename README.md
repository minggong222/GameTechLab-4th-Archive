<h1 align="center">Game Tech Lab W08 · 그림자</h1>

<p align="center">광원의 시점에서 장면 깊이를 저장해 그림자를 만드는 프로젝트입니다. 여러 광원의 섀도 맵을 아틀라스로 관리하는 흐름을 볼 수 있습니다.</p>

<p align="center"><img alt="C++" src="https://img.shields.io/badge/C%2B%2B-175D87?style=flat-square"> <a href="https://github.com/minggong222/NogEngine">NogEngine 주차별 목차</a> · <a href="https://github.com/Kimyoungkyun-jg/week8team7">원본 팀 저장소</a></p>

## 핵심 기능

| 분야 | 기능 | 학습 노트 |
| --- | --- | --- |
| **그림자** | 광원별 섀도 맵 · Caster/Receiver · Depth Bias · PCF/PCSS | [W08 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w08) |

## 코드 둘러보기

- [QuadTree.h](https://github.com/minggong222/NogEngine-Week08/blob/portfolio/Source/Runtime/Math/QuadTree.h)
- [ShadowPreview.hlsl](https://github.com/minggong222/NogEngine-Week08/blob/portfolio/Resources/Shader/ShadowPreview.hlsl)
- [LightRenderData.h](https://github.com/minggong222/NogEngine-Week08/blob/portfolio/Source/Runtime/Render/LightRenderData.h)

## 프로젝트 열기

- Visual Studio 솔루션 [Hitori.slnx](https://github.com/minggong222/NogEngine-Week08/blob/portfolio/Hitori.slnx)
- [원본 README](https://github.com/minggong222/NogEngine-Week08/blob/main/README.md)
- [원본 소스 기준](https://github.com/Kimyoungkyun-jg/week8team7/tree/main)
