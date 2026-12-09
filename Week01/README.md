<h1 align="center">The Last Circle</h1>

<p align="center"><strong>KRAFTON JUNGLE · GAME TECH LAB 4 · WEEK 01</strong></p>

<p align="center">
  <a href="#소개">소개</a> · <a href="#핵심-기능">핵심 기능</a> · <a href="#동작-흐름">동작 흐름</a> · <a href="#빌드-및-실행">빌드 및 실행</a> · <a href="#팀">팀</a>
</p>

## 소개

사방에서 밀려오는 적을 피해 제한 시간까지 생존하는 2D 탑다운 로그라이트입니다. 이동과 조준을 동시에 처리하고, 전투 중 모은 경험치로 무기와 능력치를 강화합니다.

[W01 학습 노트](https://minggong222.github.io/nogengine-study-notes/#w01) · [전체 주차 목차](https://github.com/minggong222/NogEngine#주차별-기능)

## 핵심 기능

| 기능 | 설명 |
| --- | --- |
| **이동·조준** | WASD 또는 방향키로 이동하고, 마우스 왼쪽 버튼으로 커서 방향에 사격합니다. |
| **성장** | 경험치로 레벨을 올리고 무기와 능력치를 강화합니다. 도끼와 마늘처럼 동작 방식이 다른 스킬이 있습니다. |
| **게임 상태** | 제한 시간을 버티면 클리어되고, 체력이 소진되면 게임 오버가 됩니다. UI에서 스코어를 확인할 수 있습니다. |

## 동작 흐름

1. 게임 시작
2. 입력 처리
3. 적 이동과 투사체 갱신
4. 충돌과 피해 처리
5. 경험치·스코어 갱신
6. 클리어 또는 게임 오버

**따라갈 코드**  
[ItemEXP.cpp](TheLastCircle/Week0/ItemEXP.cpp) · [GameManager.cpp](TheLastCircle/Week0/GameManager.cpp) · [ProjectileAxe.cpp](TheLastCircle/Week0/ProjectileAxe.cpp) · [CharacterPlayer.cpp](TheLastCircle/Week0/CharacterPlayer.cpp) · [ProjectileGarlic.cpp](TheLastCircle/Week0/ProjectileGarlic.cpp)

## 빌드 및 실행

**준비 환경**  
Visual Studio 2026의 C++ 데스크톱 개발 워크로드와 Windows SDK가 필요합니다. 프로젝트의 플랫폼 도구 집합은 `v145`입니다.

```powershell
git clone https://github.com/minggong222/TechLab-Week01.git
cd TechLab-Week01
```

1. [Week0.sln](TheLastCircle/Week0/Week0.sln)을 열고 `Debug | x64`를 선택합니다. `Week0`를 시작 프로젝트로 설정하고 F5로 실행합니다.
2. 타이틀에서 게임을 시작한 뒤 WASD 또는 방향키로 이동하고 마우스 왼쪽 버튼으로 사격합니다. 경험치를 줍고 제한 시간을 버티면 성장과 종료 흐름을 확인할 수 있습니다.

[기존 프로젝트 안내](https://github.com/minggong222/TechLab-Week01/blob/main/README.md)

## 팀

| 항목 | 내용 |
| --- | --- |
| 프로젝트 | 크래프톤 정글 Game Tech Lab 4기 · 01주차 10팀 |
| 제출 자료에서 확인한 팀원 | 김민곤, 이재용, 최강인 |
| 김민곤 작업 | 무기 스킬, 경험치 및 레벨업 강화 |
| 기준 브랜치 | [main](https://github.com/minggong222/TechLab-Week01/tree/main) |

[원본 저장소](https://github.com/JungleTechLabWeek1CLK/TheLastCircle)
