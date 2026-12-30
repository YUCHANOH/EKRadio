<img src="icon.svg" width="96" alt="">

# EKRadio - ETS2 Korea Radio

유로트럭 시뮬레이터 2에서 한국 라디오(서울 기준)를 듣게 해 주는 맥 앱입니다.

<img src="docs/screenshot.jpg" width="420" alt="EKRadio 화면: 라디오 시작, 게임 설치, 유로트럭 폴더, 로고가 붙은 채널 목록">

## 채널

KBS 1라디오 · 해피FM · 3라디오 · 클래식FM · 쿨FM, MBC 표준FM · FM4U, SBS 파워FM · 러브FM, CBS 표준FM · 음악FM, TBS FM · eFM, EBS FM, YTN 라디오, 국악방송. 인터넷 방송 주소가 있으면 직접 추가할 수도 있습니다.

## 만들기

macOS 14 이상, Xcode 명령어 도구, ffmpeg가 필요합니다.

```bash
xcode-select --install
brew install ffmpeg
./build.sh
```

## 사용법

1. `EKRadio.app`을 열고 **설치**를 누르면 게임 라디오 목록에 채널이 들어갑니다.
2. **시작**을 누르고 게임하는 동안 켜 둡니다. 창을 닫으면 꺼집니다.
3. 게임의 라디오 화면에서 한국 방송(`KO`)을 고릅니다.

게임을 켠 채로 설치하거나 채널을 바꿨다면 게임을 다시 시작해야 보입니다.

## 작동 방식

- 방송사 주소는 자주 만료되고 형식도 제각각이라, 앱이 켜져 있는 동안 `radio_kr.py`가 그때그때 새 주소를 받아 MP3로 바꾼 뒤 `127.0.0.1:18951`로 게임에 넘겨줍니다.
- 유로트럭 폴더의 `live_streams.sii`에 채널을 넣고 뺍니다. 처음 고칠 때 원본을 `live_streams.sii.bak`으로 남깁니다.
- 맥 기본 폴더는 `~/Library/Application Support/Euro Truck Simulator 2`이고, 앱에서 바꿀 수 있습니다.
- 앱에서 고친 채널은 `~/Library/Application Support/EKRadio/channels.json`에 저장됩니다.

테스트: `python3 test_radio_kr.py`

## 알림

개인 청취용 비공식 앱이며 SCS Software나 방송사와 관련이 없습니다. 방송 내용과 로고의 권리는 각 방송사에 있습니다.
