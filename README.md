<img src="icon.svg" width="96" alt="">

# EKRadio - ETS2 Korea Radio

유로트럭 시뮬레이터 2에서 전국의 한국 라디오를 듣게 해 주는 맥·윈도우 앱입니다.

<img src="docs/screenshot.jpg" width="420" alt="EKRadio 화면: 라디오 시작, 게임 설치, 유로트럭 폴더, 지역별로 묶인 채널 목록">

## 채널

전국 16개 시도의 채널 183개가 지역별로 묶여 있습니다. KBS·MBC·CBS 지역국, 지역 민영방송, 교통방송, 종교방송, 공동체라디오 등입니다. 처음에는 서울의 16개만 켜져 있고, 여러 지역의 채널을 섞어 켤 수 있습니다. **선택한 채널만 보기**를 켜면 켠 채널만 보입니다. 인터넷 방송 주소가 있으면 직접 추가할 수도 있습니다.

인터넷으로 방송하지 않거나 주소를 확인하지 못한 방송국은 없습니다(광주MBC, 원주MBC 표준FM 등). 대전·세종·충남은 큰 방송국이 대전에 있어 대전광역시에 모여 있습니다.

## 설치

[릴리스](https://github.com/YUCHANOH/EKRadio/releases/latest)에서 컴퓨터에 맞는 파일을 받습니다. 따로 설치할 프로그램은 없습니다.

**윈도우** (64비트 윈도우 10·11)

1. `EKRadio-<버전>-Setup.exe`를 실행하고 안내대로 설치합니다. 관리자 권한은 필요 없습니다.
2. 서명하지 않은 프로그램이라 "Windows의 PC 보호"가 나오면 **추가 정보 → 실행**을 누릅니다.

**맥** (macOS 14 이상, 인텔과 애플 실리콘)

1. `EKRadio-<버전>.pkg`를 더블클릭하고 안내대로 설치합니다.
2. 애플 인증을 받지 않은 프로그램이라 막히면 **시스템 설정 → 개인정보 보호 및 보안**에서 **그래도 열기**를 누릅니다.

새 버전은 앱을 켤 때마다 확인합니다(1.3부터). **업데이트**가 보이면 눌러 설치 파일을 받고, 열린 설치 프로그램의 안내대로 덮어 설치합니다. 채널 설정은 그대로 남습니다.

지우려면 먼저 EKRadio에서 **삭제**를 눌러 게임에서 채널을 뺍니다. 그다음 윈도우는 **설정 → 앱**에서 제거하고, 맥은 응용 프로그램 폴더의 앱을 휴지통으로 옮깁니다.

## 사용법

1. 유로트럭을 한 번 실행해 라디오를 연 뒤 게임을 끕니다. (이미 라디오를 써 봤다면 건너뜁니다.)
2. EKRadio를 열고 들을 채널을 켠 뒤 **설치**를 누르면 게임 라디오 목록에 채널이 들어갑니다.
3. **시작**을 누르고 게임하는 동안 켜 둡니다. 창을 닫으면 꺼집니다.
4. 게임의 라디오 화면에서 한국 방송(`KO`)을 고릅니다.

게임을 켠 채로 설치하거나 채널을 바꿨다면 게임을 다시 시작해야 보입니다.

## 직접 빌드하기

처음 한 번은 ffmpeg와 LAME 소스(약 15MB)를 받아 빌드합니다. 결과는 `build` 폴더에 생깁니다.

맥은 Xcode 명령어 도구(`xcode-select --install`)만 있으면 됩니다.

```bash
./build.sh   # build/EKRadio.app 과 build/EKRadio-<버전>.pkg
./test.sh    # 테스트
```

윈도우는 PowerShell 7, .NET 10 SDK, MSYS2, Inno Setup 6이 필요합니다. 저장소에 올리면 GitHub Actions가 빌드와 테스트를 대신 합니다.

```powershell
./windows/build.ps1                  # build/EKRadio-<버전>-Setup.exe
dotnet run --project windows/tests   # 테스트
```

## 작동 방식

- 방송사 주소는 자주 만료되고 형식도 제각각이라, 앱이 켜져 있는 동안 그때그때 새 주소를 받아 MP3로 바꾼 뒤 `127.0.0.1:18951`로 게임에 넘겨줍니다.
- 유로트럭 폴더의 `live_streams.sii`에 채널을 넣고 뺍니다. 처음 고칠 때 원본을 `live_streams.sii.bak`으로 남깁니다.
- 유로트럭 폴더는 자동으로 찾고 앱에서 바꿀 수 있습니다. 기본 위치는 윈도우 `문서\Euro Truck Simulator 2`, 맥 `~/Library/Application Support/Euro Truck Simulator 2`입니다.
- 앱에서 고친 채널은 윈도우 `%APPDATA%\EKRadio`, 맥 `~/Library/Application Support/EKRadio`의 `channels.json`에 저장됩니다.

## 알림

개인 청취용 비공식 앱이며 SCS Software나 방송사와 관련이 없습니다. 방송 내용과 로고의 권리는 각 방송사에 있습니다.

앱에는 [FFmpeg](https://ffmpeg.org)(LGPL 2.1 이상)와 [LAME](https://lame.sourceforge.io)(LGPL)이 들어 있습니다. 윈도우용에는 [.NET](https://dotnet.microsoft.com)(MIT)도 들어 있습니다. 빌드 방법은 `build-ffmpeg.sh`와 `windows/build-ffmpeg.sh`에, 라이선스 전문은 앱의 `licenses` 폴더에 있습니다.
