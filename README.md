<div align="center">

<img src="images/icon.png" alt="MatchaMusic 앱 아이콘" width="112">

# MatchaMusic

**Apple Music을 틀면 모니터가 무대로 바뀌는 Mac 앱**

화면 테두리에는 앨범 색 빛이 돌고, 가사는 노래에 맞춰 한 단어씩 쌓입니다.

[시작하기](#시작하기) · [사용법](#사용법) · [권한과 개인정보](#권한과-개인정보) · [로드맵](#로드맵) · [개발하기](#개발하기)

![macOS 15 이상](https://img.shields.io/badge/macOS-15%2B-111?logo=apple)
![Swift 6](https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white)
[![MIT 라이선스](https://img.shields.io/badge/license-MIT-A8D470)](LICENSE)

</div>

![분홍 앨범 아트 옆에 가사가 한 단어씩 쌓이고, 화면 테두리에 분홍 빛이 도는 무대](images/stage-berry.jpg)

> [!NOTE]
> 만드는 중입니다. 아직 내려받을 수 있는 버전이 없어 지금은 [직접 빌드](#직접-빌드하기)해야 합니다.

## 소개

밤에 음악을 틀어 두고 공부하거나 쉴 때, 모니터에 띄워 두고 바라보는 앱입니다. 노래를 틀면 무대가 저절로 열리고, 그 뒤로는 손댈 것이 없습니다.

- **테두리 빛**: 앨범 아트에서 뽑은 색이 모든 화면의 가장자리를 돕니다. 다른 앱을 쓰는 동안에도 보이고, 클릭을 막지 않습니다.
- **움직이는 가사**: 부르는 단어가 색 상자와 함께 나타나 아래에서부터 쌓입니다. 길게 부르는 단어는 크게 나오고, `비`나 `rain`처럼 뜻이 분명한 단어에는 아이콘이 붙습니다.
- **앨범 아트 무대**: 간주가 길거나 가사가 없는 곡에서는 앨범 아트가 화면 가운데로 옵니다.
- **방해하지 않는 창**: 무대가 스스로 열릴 때 키보드 입력을 빼앗지 않습니다. 글을 쓰던 중이면 뒤에서 열립니다.

무료이고, 계정과 광고가 없습니다.

![주황 앨범 아트 옆에 한글 가사가 쌓인 무대](images/stage-lantern.jpg)

<div align="center"><sub>그림 속 노래와 앨범 아트는 앱에 든 가상의 데모 곡입니다.</sub></div>

## 시작하기

### 필요한 것

- macOS 15 이상의 Mac. Apple Silicon과 Intel용으로 빌드하지만, 실제로 실행해 본 것은 Apple Silicon의 macOS 27.3뿐입니다.
- Mac의 음악 앱(Apple Music)
- 가사를 받을 인터넷 연결

### 설치

첫 버전이 나오면 이렇게 설치합니다.

1. [릴리즈 페이지](https://github.com/TeamOpenOrbit/MatchaMusic/releases)에서 `MatchaMusic-버전.dmg`를 받습니다.
2. DMG를 열고 MatchaMusic을 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
3. 응용 프로그램 폴더에서 MatchaMusic을 엽니다.

### 처음 열기

Apple 공증을 받지 않은 앱이라 처음 한 번은 macOS가 막습니다. 이렇게 풉니다.

1. 경고 창에서 **완료**를 누릅니다. **휴지통으로 이동**은 누르지 않습니다.
2. **시스템 설정 > 개인정보 보호 및 보안**을 열고 아래쪽 **보안**까지 내립니다.
3. MatchaMusic 옆의 **그래도 열기**를 누릅니다. 버튼이 없으면 앱을 한 번 더 열어 봅니다. 앱을 열려고 한 뒤 약 1시간 동안만 보입니다.
4. 다시 뜨는 창에서도 열기를 고르고, 암호를 물으면 Mac 로그인 암호를 넣습니다.

자세한 설명은 Apple의 [알 수 없는 개발자의 Mac 앱 열기](https://support.apple.com/ko-kr/guide/mac-help/mh40616/mac)에 있습니다.

앱이 열리면 안내 창이 뜹니다. **음악 앱 연결**을 누르고, macOS가 물으면 **허용**합니다. 이제 노래를 틀면 무대가 열립니다.

## 사용법

무대는 노래를 틀면 저절로 열립니다. 3초 동안 마우스와 키보드를 쓰지 않으면 버튼이 사라지고, 마우스를 움직이면 다시 나옵니다.

| 키 | 하는 일 |
|---|---|
| `Space` | 재생, 일시정지 |
| `F` | 전체 화면 |
| `Esc` | 무대에서 나가기. 다음 곡에서 다시 열립니다 |
| `Tab`, `Shift`+`Tab` | 버튼 고르기 |
| `⌘W` | 창 닫기 |

메뉴 막대의 음표 아이콘에서는 이런 일을 합니다.

- 무대 열기
- 테두리 빛 켜고 끄기
- 빛 프레임 고르기: 초당 60프레임이 더 부드럽고, 30프레임(기본)은 CPU를 절반쯤 씁니다.
- 처음 안내 다시 보기

### 잘 안 될 때

| 증상 | 해결 |
|---|---|
| 곡이 나오지 않고 권한이 필요하다고 함 | **시스템 설정 > 개인정보 보호 및 보안 > 자동화 > MatchaMusic**에서 **음악**을 켭니다. |
| 가사 대신 앨범 아트만 나옴 | [LRCLIB](https://lrclib.net)에 시간 정보가 있는 가사가 없는 곡입니다. 인터넷이 끊겼다면 15초마다 다시 시도합니다. |
| 단어가 노래와 조금 어긋남 | 가사에 줄 시간만 있으면 단어 시간은 음절 수로 추정합니다. |

### 업데이트

새 버전이 나오면 메뉴에 **새 버전 받기**가 생깁니다. 앱이 스스로 내려받거나 설치하지는 않습니다.

1. 메뉴에서 **MatchaMusic 종료**를 누릅니다.
2. 새 DMG를 받아 응용 프로그램 폴더의 앱을 바꿉니다.
3. 새 버전도 처음 한 번은 막히므로 [처음 열기](#처음-열기)를 다시 따라 합니다.

<details>
<summary><b>지우기</b></summary>

<br>

메뉴에서 앱을 종료하고 응용 프로그램 폴더의 MatchaMusic을 휴지통에 버립니다. 남은 설정까지 지우려면 터미널에서 아래 명령을 실행합니다. 되돌릴 수 없습니다.

| 남는 것 | 지우는 명령 |
|---|---|
| 설정 | `defaults delete io.github.teamopenorbit.matchamusic` |
| 그래픽 캐시 | `rm -rf "$(getconf DARWIN_USER_CACHE_DIR)io.github.teamopenorbit.matchamusic"` |
| 음악 앱 권한 기록 | `tccutil reset AppleEvents io.github.teamopenorbit.matchamusic` |

</details>

## 권한과 개인정보

macOS 권한은 **자동화 > 음악** 하나만 묻습니다. 지금 곡의 정보, 재생 위치, 앨범 아트, 플레이리스트를 읽는 데 씁니다. 음악을 조작하는 것은 버튼, 단축키, 플레이리스트를 누를 때뿐입니다.

인터넷으로 보내는 것은 두 가지입니다. 여느 웹 요청처럼 받는 쪽은 IP 주소를 알 수 있습니다.

| 받는 곳 | 언제 | 보내는 것 |
|---|---|---|
| [LRCLIB](https://lrclib.net) (가사) | 무대가 열려 있고 곡이 바뀔 때 | 곡 제목, 가수, 앱 이름과 버전 |
| GitHub (새 버전 확인) | 하루에 한 번까지 | 앱 이름 |

사용 기록을 모으지 않고, 가사와 앨범 아트, 음원을 디스크에 저장하지 않습니다.

## 로드맵

- [x] 앨범 색으로 도는 테두리 빛
- [x] 앨범 아트와 단어별 가사 무대
- [x] 처음 안내와 새 버전 알림
- [ ] 첫 릴리즈
- [ ] 꾸미기: 빛, 색, 글꼴, 가사 상자 모양 고르기
- [ ] 가사 스타일 추가: 볼록 렌즈로 본 듯 휜 스택, 별과 선으로 잇는 별자리
- [ ] 음악의 박자에 맞춰 움직이는 빛
- [ ] 시계 장면

## 개발하기

### 직접 빌드하기

Xcode 16 이상이 필요합니다. 외부 라이브러리는 쓰지 않습니다.

```sh
git clone https://github.com/TeamOpenOrbit/MatchaMusic.git
cd MatchaMusic
scripts/build-app.sh          # build/MatchaMusic.app을 만듭니다
open build/MatchaMusic.app    # 앱을 엽니다
```

음악 앱과 권한 없이 가상의 곡으로 먼저 볼 수도 있습니다. 앱이 이미 떠 있으면 종료한 뒤 실행합니다.

```sh
open build/MatchaMusic.app --args --demo
```

직접 빌드한 앱은 임시로 서명됩니다. 그래서 다시 빌드하면 macOS가 권한을 또 물을 수 있습니다.

### 구조

| 폴더 | 내용 |
|---|---|
| `Sources/MatchaCore` | 가사 해석, 단어 시간, 색, 배치 계산. 화면과 네트워크를 모릅니다 |
| `Sources/MatchaMusic` | 음악 앱 연결, 가사 내려받기, 창, Metal로 그리기 |
| `Tests` | 두 타깃의 테스트. `swift test`로 돌립니다 |
| `scripts` | 앱 빌드, 서명 인증서와 DMG 만들기 |

가사의 위치는 모두 노래 시간만으로 계산합니다. 앞 프레임을 기억하지 않으므로 탐색하거나 일시정지해도 어긋남이 쌓이지 않습니다.

<details>
<summary><b>배포 파일 만들기</b> (관리자용)</summary>

<br>

1. 처음 한 번만 `scripts/make-certificate.sh`로 서명 인증서를 만듭니다. 로그인 키체인에 `MatchaMusic Release`가 생깁니다.
2. 키체인 접근에서 인증서와 개인 키를 `.p12`로 내보내 안전한 곳에 둡니다. 저장소에는 올리지 않습니다. macOS가 권한을 이 인증서에 묶어 기억하므로, 키를 잃으면 모든 사용자가 권한을 다시 허용해야 합니다.
3. `scripts/release.sh 1.2.3`을 실행하면 `build/MatchaMusic-1.2.3.dmg`가 만들어집니다. 올리지는 않습니다.
4. GitHub 릴리즈의 태그는 `v1.2.3` 모양으로 답니다. 앱이 이 태그로 새 버전을 알아봅니다.

</details>

### 기여와 문의

버그, 질문, 제안은 [이슈](https://github.com/TeamOpenOrbit/MatchaMusic/issues)에 남겨 주세요. 버그라면 macOS 버전과 Mac 기종을 함께 적어 주시면 도움이 됩니다.

코드를 고쳤다면 `swift test`가 통과하는지 확인하고 풀 리퀘스트를 보내 주세요. 실제 노래의 가사, 앨범 아트, 음원은 저장소에 넣지 않습니다. 테스트에는 직접 지은 문장을 씁니다.

[TeamOpenOrbit](https://github.com/TeamOpenOrbit)에서 만들고 관리합니다.

## 라이선스와 감사

[MIT 라이선스](LICENSE)로 공개합니다. 가사는 누구나 쓸 수 있게 열어 둔 [LRCLIB](https://lrclib.net)에서 받습니다.
