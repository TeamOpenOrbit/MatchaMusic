# MatchaMusic

Apple Music을 틀면 화면 테두리에 앨범 색 빛이 돌고, 가사가 노래에 맞춰 움직이는 Mac 앱입니다. 모니터에 띄워 두고 바라보기 좋게 만듭니다.

![분홍 앨범 아트 옆에 가사가 한 단어씩 쌓이고, 화면 테두리에 분홍 빛이 도는 무대](images/stage-berry.jpg)

![주황 앨범 아트 옆에 한글 가사가 쌓인 무대](images/stage-lantern.jpg)

그림은 앱에 든 가상의 데모 곡으로 만들었습니다.

## 필요한 것

- macOS 15 이상. Apple Silicon과 Intel용으로 빌드합니다. 직접 실행해 본 것은 Apple Silicon의 macOS 27.3뿐입니다.
- 음악 앱(Apple Music)
- 가사를 받을 인터넷 연결

## 설치

1. [릴리즈 페이지](https://github.com/TeamOpenOrbit/MatchaMusic/releases)에서 `MatchaMusic-버전.dmg`를 받습니다. 아직 릴리즈가 없으면 [직접 빌드](#직접-빌드하기)합니다.
2. DMG를 열고 MatchaMusic을 옆의 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
3. 응용 프로그램 폴더에서 MatchaMusic을 엽니다.

## 처음 열기

Apple 공증을 받지 않은 앱이라 처음 한 번은 macOS가 막습니다.

1. 경고 창에서 **완료**를 누릅니다. **휴지통으로 이동**은 누르지 않습니다.
2. Apple 메뉴 > **시스템 설정** > **개인정보 보호 및 보안**을 열고 아래의 **보안**까지 내립니다.
3. MatchaMusic 옆의 **그래도 열기**를 누릅니다. 이 버튼은 앱을 열려고 한 뒤 약 1시간 동안만 보입니다. 없으면 앱을 다시 열어 봅니다.
4. 다시 뜨는 창에서도 열기를 고르고, 암호를 물으면 로그인 암호를 넣습니다.

Apple의 설명: [알 수 없는 개발자의 Mac 앱 열기](https://support.apple.com/ko-kr/guide/mac-help/mh40616/mac)

앱이 열리면 안내 창이 뜹니다. **음악 앱 연결**을 누르고 macOS가 물으면 **허용**합니다. 그다음 노래를 틀면 무대가 열립니다.

## 쓰는 법

메뉴 막대의 음표 아이콘에서 무대를 열고, 테두리 빛을 켜고 끄고, 처음 안내를 다시 봅니다.

| 무대에서 누르는 키 | 하는 일 |
|---|---|
| `Space` | 재생, 일시정지 |
| `F` | 전체 화면 |
| `Esc` | 무대에서 나가기 |
| `Tab`, `Shift`+`Tab` | 버튼 고르기 |
| `⌘W` | 창 닫기 |

## 권한

묻는 권한은 하나뿐입니다.

| 권한 | 쓰는 곳 |
|---|---|
| 자동화 > 음악 | 지금 곡의 이름, 가수, 재생 위치, 앨범 아트, 플레이리스트를 읽습니다. 재생 버튼이나 플레이리스트를 누를 때만 음악 앱을 조작합니다. |

거부했다면 시스템 설정 > 개인정보 보호 및 보안 > 자동화 > MatchaMusic에서 **음악**을 켭니다.

## 업데이트

새 버전이 나오면 메뉴에 **새 버전 받기**가 생깁니다. 누르면 릴리즈 페이지가 열립니다. 앱이 스스로 내려받거나 설치하지는 않습니다.

1. 메뉴에서 **MatchaMusic 종료**를 누릅니다.
2. 새 DMG를 받아 응용 프로그램 폴더의 앱을 바꿉니다.
3. 새 버전도 처음 한 번은 막힙니다. [처음 열기](#처음-열기)를 다시 따라 합니다.

모든 버전을 같은 인증서로 서명해 음악 앱 권한이 유지되게 합니다. 다시 물으면 허용하면 됩니다.

## 지우기

메뉴에서 앱을 끄고 응용 프로그램 폴더의 MatchaMusic을 휴지통에 버립니다. 남는 것은 아래 셋이고, 터미널에서 지웁니다.

| 남는 것 | 지우는 명령 |
|---|---|
| 설정: `~/Library/Preferences/io.github.teamopenorbit.matchamusic.plist` | `defaults delete io.github.teamopenorbit.matchamusic` |
| 그래픽 캐시: `/var/folders` 아래의 `io.github.teamopenorbit.matchamusic` 폴더 | `rm -rf "$(getconf DARWIN_USER_CACHE_DIR)io.github.teamopenorbit.matchamusic"` |
| 음악 앱 권한 기록 | `tccutil reset AppleEvents io.github.teamopenorbit.matchamusic` |

## 개인정보

바깥으로 보내는 것은 두 가지입니다. 두 곳 모두 여느 웹 요청처럼 IP 주소를 보게 됩니다.

| 받는 곳 | 언제 | 보내는 것 |
|---|---|---|
| [LRCLIB](https://lrclib.net) (가사) | 무대가 열려 있고 곡이 바뀔 때 | 곡 제목, 가수, 앱 이름과 버전 |
| GitHub API (새 버전 확인) | 하루에 한 번까지 | 앱 이름 |

계정, 사용 기록 수집, 광고는 없습니다. 가사, 앨범 아트, 음원은 디스크에 저장하지 않습니다.

## 직접 빌드하기

macOS 15 이상과 Xcode 16 이상이 필요합니다. 외부 라이브러리는 쓰지 않습니다.

```sh
scripts/build-app.sh
open build/MatchaMusic.app
```

- 이렇게 만든 앱은 임시 서명이라 다시 빌드하면 권한을 또 물을 수 있습니다.
- 버전이 `0.0.0`이라 릴리즈가 있으면 새 버전 알림이 뜹니다. `scripts/build-app.sh 1.2.3`처럼 버전을 줄 수 있습니다.
- 음악 앱 없이 보려면 `open build/MatchaMusic.app --args --demo`를 씁니다.
- 테스트는 `swift test`로 돌립니다.

### 배포 파일 만들기

1. 처음 한 번만 `scripts/make-certificate.sh`로 서명 인증서를 만듭니다. 로그인 키체인에 `MatchaMusic Release`가 생깁니다.
2. 키체인 접근에서 이 인증서와 개인 키를 `.p12`로 내보내 안전한 곳에 둡니다. 저장소에는 올리지 않습니다. 키를 잃으면 모든 사용자가 권한을 다시 허용해야 합니다.
3. `scripts/release.sh 1.2.3`을 실행하면 `build/MatchaMusic-1.2.3.dmg`가 만들어집니다. 올리지는 않습니다.
4. GitHub 릴리즈의 태그는 `v1.2.3` 모양이어야 앱이 새 버전을 알아봅니다.

## 라이선스

[MIT](LICENSE)
