# MatchaMusic

Apple Music을 틀면 화면 테두리에 앨범 색 빛이 돌고, 가사가 노래에 맞춰 움직이는 Mac 앱입니다. 모니터에 띄워 두고 바라보기 좋게 만듭니다.

> 만드는 중입니다. 아직 내려받을 수 있는 버전이 없습니다.

## 직접 빌드하기

macOS 15 이상과 Xcode 16 이상이 필요합니다. 외부 라이브러리는 쓰지 않습니다.

```sh
scripts/build-app.sh
open build/MatchaMusic.app
```

메뉴 막대에 음표 아이콘이 생깁니다. 테스트는 `swift test`로 돌립니다.

## 라이선스

[MIT](LICENSE)
