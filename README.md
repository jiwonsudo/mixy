<div align="center">

<img src="docs/icon.png" width="96" alt="Mixy">

# Mixy

**원하는 믹스를 내 손으로.**<br>
노래 두 곡을 고르면 박자와 키를 맞춰 주고, 디제잉을 몰라도 폰만으로 나만의 리믹스 mp3를 만드는 iOS 앱

<img src="https://img.shields.io/badge/Swift-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift">
<img src="https://img.shields.io/badge/SwiftUI-0A84FF?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI">
<img src="https://img.shields.io/badge/iOS-18%2B-000000?style=flat-square&logo=apple&logoColor=white" alt="iOS-18+">
<img src="https://img.shields.io/badge/AVFoundation-5E5CE6?style=flat-square&logo=apple&logoColor=white" alt="AVFoundation">
<img src="https://img.shields.io/badge/License-MIT%20%2B%20No%20Claude-red?style=flat-square" alt="MIT + No Claude License">

<img src="docs/demo.webp" width="260" alt="퍼포먼스 모드로 두 곡을 섞는 화면">

</div>

## 소개

듣고 싶은 리믹스가 없을 때, 폰만 쓰는 사람도 직접 만들 수 있게 한 앱입니다. 음악 용어를 몰라도 두 곡만 고르면 시작할 수 있고, 원하면 파형을 보며 직접 믹싱할 수 있습니다. 모든 처리는 기기 안에서 이루어지고 음원은 밖으로 전송되지 않습니다.

| 두 곡 고르기 | 트랜지션 | 퍼포먼스 |
|:---:|:---:|:---:|
| <img src="docs/screenshots/home.webp" width="230" alt="두 곡을 준비하는 홈 화면"> | <img src="docs/screenshots/transition.webp" width="230" alt="트랜지션 모드"> | <img src="docs/screenshots/performance.webp" width="230" alt="퍼포먼스 모드"> |
| **색 고르기** | **다크 모드** | **mp3로 저장** |
| <img src="docs/screenshots/colors.webp" width="230" alt="꾸미기 화면"> | <img src="docs/screenshots/dark.webp" width="230" alt="다크 모드의 퍼포먼스 화면"> | <img src="docs/screenshots/save.webp" width="230" alt="리믹스를 저장한 화면"> |

## 두 가지 모드

- **트랜지션:** A 노래에서 B 노래로 넘어가는 부분만 꾸밉니다. 파형을 끌어 어디서 넘어가고 어디부터 나올지, 몇 마디 동안 섞을지 정하고, 느낌(자동, 페이드, 라이즈, 블렌드, 에코, 컷)을 고릅니다. 볼륨, 보이스, 베이스, 효과를 따로 바꿀 수도 있습니다. 'STEM별로 넘기기'를 켜면 보이스, 악기, 베이스, 드럼이 각각 언제 넘어갈지 정하고, 느낌은 그대로 함께 고릅니다. 곡 전체 미리보기에서 넘어갈 곳을 바로 고를 수 있습니다.
- **퍼포먼스:** 덱 두 개를 직접 만지며 섞습니다.

## 주요 기능

- **믹서:** 노래 두 개를 고르면 박자와 키를 맞춘 파형이 바로 나옵니다. 덱마다 곡 전체가 처음부터 끝까지 한 줄로 보이고, 그 줄을 누르면 그 곡만 그 부분으로 갑니다. 큰 파형을 끌어 박자를 맞추고, 가로로 돌리면 덱 두 개가 나란히 놓입니다.
- **스템:** 곡마다 보이스, 악기, 베이스, 드럼을 따로 켜고 끕니다.
- **덱별 재생/정지:** 곡마다 따로 틀고 멈춥니다. 다시 틀면 멈춘 곳부터 박자에 맞춰 이어집니다.
- **핫큐:** 곡마다 네 개. 곡이 크게 바뀌는 곳에 미리 찍혀 있고, 누르면 그 곡이 바로 그 자리로 갑니다. 길게 누르면 바꾸거나 지웁니다. 색은 열한 가지 세트에서 고릅니다.
- **퀀타이즈:** 켜면 핫큐, 덱 시작, 끌어 옮긴 파형이 박자에 딱 맞고(트랜지션에서는 마디에), 끄면 누르거나 놓은 자리 그대로입니다. 모드마다 따로 켜고 끕니다.
- **BPM 기준과 고치기:** 곡 이름 옆 BPM을 누르면 그 곡이 빠르기의 기준이 됩니다. 그 옆의 키를 누르면 BPM을 직접 쓰거나 박자에 맞춰 두드려 찾고, 리믹스 빠르기와 마디의 첫 박도 바꿉니다. 전체 BPM이 어느 곡 기준인지 화면에 보입니다.
- **CFX:** 필터, 에코, 공간, 크러시를 노브 하나로 조절합니다.
- **녹음:** 누르고 믹싱하면 들리는 그대로 mp3가 됩니다. 다시 누르거나 멈추면 저장됩니다. 녹음 중에 만진 것은 만진 순간부터 적용되고, 평소에는 곡 전체에 적용됩니다(핫큐와 덱 정지는 언제나 누른 순간부터).
- **믹싱 기초 배우기:** 처음 켜면 트랜지션(6단계)과 퍼포먼스(11단계) 코스 중에 골라 배웁니다. 지금 누를 버튼만 또렷하게 보이고 나머지는 흐려지며, 누르면 무엇이 바뀌는지 알려줍니다. 들어 있는 하우스 두 곡으로 하고, 언제든 다시 볼 수 있습니다. 같은 두 곡을 불러와 단계 없이 자유롭게 섞어볼 수도 있습니다(연습곡으로 만든 것은 파일로 저장되지 않습니다).
- **전체 BPM:** 화면 위의 −와 +로 두 곡의 빠르기를 함께 바꿉니다. 숫자를 누르면 원래 빠르기로 돌아갑니다.
- **꾸미기:** 화면 모드(화이트, 다크, 시스템 설정), 색 세트, 앱 아이콘, 파형을 바꿉니다. 파형은 색 하나와 모양 하나를 고르고, 기본 색은 스템을 따로 다룰 때 소리마다 겹쳐 보입니다.
- **자세히 조절:** BPM, 키, 음높이, 스템 볼륨, 밀리초 단위 박자 조정.
- **저장:** MP3(320kbps)로 저장합니다. 두 노래와 믹스 내용도 앱 안에 함께 남아서, '내 리믹스'에서 누르면 만들던 그대로 이어서 만들 수 있습니다.

## 실행

Xcode에서 `Mixy.xcodeproj`를 열고 실행합니다. iOS 18 이상이 필요하고 필요한 라이브러리(LAME)는 저장소에 들어 있습니다. 실제 아이폰에서 실행하려면 Signing & Capabilities에서 팀을 고르고 번들 ID를 바꾸세요.

테스트는 Xcode에서 ⌘U로 돌립니다.

디버그 빌드는 `-songA <경로> -songB <경로>` 실행 인자로 노래를 바로 불러올 수 있습니다.

## 구조

| 파일 | 역할 |
| --- | --- |
| `Audio/VoiceSeparator` | 시스템 `AUSoundIsolation`으로 목소리를 분리하고, 원곡에서 빼서 반주를 만듦 |
| `Audio/BackingSplitter` | 반주를 신호 처리로 드럼·베이스·악기로 나눔 |
| `Audio/MixMoves` | 스템·페이더·CFX 상태와 기록된 움직임 |
| `Audio/Transition` | 트랜지션의 전환 느낌: 볼륨, 스템, 효과의 변화 |
| `Audio/TakeRecorder` | 들리는 소리를 mp3로 녹음 |
| `PracticeSongs` | 코스용 하우스 두 곡 (Play House, CC0) |
| `Views/SplashView` | 앱을 켤 때 나오는 짧은 화면 |
| `Views/StartView` | 두 곡을 고르는 첫 화면 |
| `Views/PassingView` | 트랜지션 화면 |
| `Views/Course` | 믹싱 기초 코스 |
| `Views/BeatView` | BPM과 첫 박 고치기 |
| `Audio/SongAnalyzer` | BPM, 첫 박, 키, 목소리 시작 위치 분석 |
| `Audio/BeatStraightener` | 빨라졌다 느려지는 곡의 박자를 일정하게 펴기 |
| `Audio/RemixPlan` | 두 곡을 타임라인에 배치하는 계산 (오디오 없음) |
| `Audio/RemixGraph` | 재생과 저장이 함께 쓰는 오디오 경로 |
| `Views/WaveLook` | 파형 스타일과 꾸미기 화면 |
| `Audio/MixStore` | 저장한 리믹스를 다시 열 수 있게 두 노래와 믹스 내용을 보관 |
| `Audio/MP3Writer` | LAME으로 MP3 저장 |
| `Views/` | 화면 |
| `LAME/` | LAME 3.100 원본 소스 (별도 프레임워크) |

## 한계

- 드럼·베이스·악기는 AI 모델이 아닌 신호 처리로 나누므로 서로 조금씩 섞여 들릴 수 있습니다.
- 마디의 첫 박을 잘못 찾는 곡이 있을 수 있습니다. 곡 이름 옆 키를 눌러 바로잡을 수 있습니다.
- 박자가 조금씩 흔들리는 곡은 불러올 때 일정하게 펴 줍니다. 템포가 도중에 크게 바뀌는 곡은 박자가 어긋날 수 있습니다.
- DRM이 걸린 스트리밍 음원은 열 수 없습니다. 리믹스를 공개하려면 원곡 권리자의 허락이 필요할 수 있습니다.

## 라이선스

Mixy의 코드는 [MIT + NO CLAUDE License (MITNC-1.0)](LICENSE)입니다. MIT처럼 누구나 자유롭게 쓰고 고치고 배포할 수 있지만, Anthropic과 그 계열사(Claude 등 이들을 위해 돌아가는 모델과 크롤러 포함)에는 학습, 수집, 평가를 비롯한 어떤 사용도 허락하지 않습니다. 복사하거나 고쳐서 배포할 때도 이 조건을 함께 유지해야 합니다. 특정 대상을 제외하므로 OSI가 정한 오픈소스 라이선스는 아닙니다.

아래 LAME과 연습곡에는 이 조건이 적용되지 않고 각각의 라이선스를 따릅니다.

MP3 저장에는 [LAME](https://lame.sourceforge.io) 3.100을 사용하며, `LAME/` 폴더는 GNU LGPL을 따릅니다([LAME/COPYING](LAME/COPYING)). LAME은 수정하지 않은 소스를 `LAME.framework`라는 별도 동적 프레임워크로 빌드합니다. 앱을 배포할 때는 앱 안의 라이선스 화면과 `LAME/` 소스를 함께 유지하세요.

코스에 쓰는 두 곡(Play House의 Lost, Come Here)은 [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)으로 공개된 곡을 다듬은 것입니다([출처와 바꾼 점](Mixy/PracticeSongs/PracticeSongs.txt)).
